//! Run the pinned compiler's source-to-program phase without requesting an artifact.
use compiler_types::compiler_input::CompilerSourceInput;
use language_valkyrie::compiler::{
    diagnostics::pending::{clear_pending_diagnostics, take_pending_diagnostics},
    hir::lowering::{HirError, ValkyrieCompiler},
};
use package_manager_legion::legion::{
    PlanRequest, plan, resolve_platform_target,
    workspace::{
        ProjectManifest, WorkspaceManifest, compile_source_snapshot,
        planner::{compiler_gated_out_host_providers, compiler_host_provider_bindings},
    },
};
use serde_json::json;
use std::{
    collections::{BTreeMap, BTreeSet},
    env, fs,
    path::{Path, PathBuf},
    process::ExitCode,
    thread,
};

fn main() -> ExitCode {
    let result = thread::Builder::new()
        .stack_size(128 * 1024 * 1024)
        .spawn(check)
        .expect("start checker")
        .join()
        .expect("checker panicked");
    match result {
        Ok(()) => ExitCode::SUCCESS,
        Err(error) => {
            eprintln!("{error}");
            ExitCode::FAILURE
        }
    }
}

// The seed discovers the outermost workspace. Reuse its manifest parser to
// pin member paths inside the snapshot, even when built under a live checkout.
fn frozen_members(root: &Path) -> Result<BTreeMap<String, String>, String> {
    let target = resolve_platform_target("node")
        .map_err(|e| e.to_string())?
        .platform;
    let mut packages = BTreeMap::new();
    let mut visited = BTreeSet::new();
    let mut pending = vec![root.to_owned()];
    while let Some(dir) = pending.pop() {
        if !visited.insert(dir.clone()) {
            continue;
        }
        let source = fs::read_to_string(dir.join("legions.von")).map_err(|e| e.to_string())?;
        let workspace = WorkspaceManifest::parse(&source).map_err(|e| e.to_string())?;
        for member in workspace.members {
            let path = Path::new(&member);
            if !path
                .components()
                .all(|p| matches!(p, std::path::Component::Normal(_)))
            {
                continue; // External members are never part of a frozen input.
            }
            let package = dir.join(path);
            if package.join("legions.von").is_file() {
                pending.push(package.clone());
            }
            let manifest = package.join("legion.von");
            if !manifest.is_file() {
                continue;
            }
            let text = fs::read_to_string(&manifest).map_err(|e| e.to_string())?;
            let project =
                ProjectManifest::parse(&text).map_err(|e| format!("{manifest:?}: {e}"))?;
            // Path overrides bypass the seed's target filter for unregistered
            // packages. Only pin SDKs declaring the resolved Node target.
            if let Some(sdk) = &project.sdk_vendor {
                if !sdk.targets.is_empty()
                    && !sdk.targets.iter().any(|t| t.parse().ok() == Some(target))
                {
                    continue;
                }
            }
            let rel = package
                .strip_prefix(root)
                .unwrap()
                .to_string_lossy()
                .replace('\\', "/");
            if let Some(previous) = packages.insert(project.name.clone(), rel.clone()) {
                if previous != rel {
                    return Err(format!("ambiguous frozen package: {}", project.name));
                }
            }
        }
    }
    Ok(packages)
}

fn check() -> Result<(), String> {
    let mut args = env::args_os().skip(1);
    let first = args.next().ok_or("missing project directory")?;
    if first == "--frozen-members" {
        let root = PathBuf::from(args.next().ok_or("missing snapshot directory")?);
        println!("{}", json!(frozen_members(&root)?));
        return Ok(());
    }
    let project_dir = PathBuf::from(first);
    let resolved = resolve_platform_target("node").map_err(|e| e.to_string())?;
    let plan = plan(PlanRequest {
        project_dir,
        resolved,
        output_dir: None,
    })
    .map_err(|e| format!("{e:?}"))?;
    if !plan.is_compilable() {
        return Err(format!("{:?}", plan.diagnostics));
    }
    let project = &plan.inner.project;
    let groups =
        compile_source_snapshot(&project.semantic_source_groups).map_err(|e| format!("{e:?}"))?;
    let providers = compiler_host_provider_bindings(&project.selected_host_providers)
        .map_err(|e| format!("{e:?}"))?;
    let gated = compiler_gated_out_host_providers(&project.gated_out_host_providers);
    let sources: Vec<_> = project
        .semantic_source_groups
        .iter()
        .map(|group| {
            json!({
                "dependencyKey": group.dependency_key,
                "fileCount": group.source_files.len(),
                "manifestDir": group.manifest_dir,
                "files": group.source_files,
                "directDependencies": group.direct_dependencies,
                "entry": group.is_entry,
            })
        })
        .collect();
    println!(
        "{}",
        json!({
            "project": plan.project,
            "groups": sources,
            "mountedGroups": groups.iter().map(|g| (&g.dependency_key, g.sources.len())).collect::<Vec<_>>(),
            "sourceBundleHash": plan.source_bundle_hash,
            "arch": plan.compile_arch_key,
            "providers": project.selected_host_providers,
            "lock": include_str!("../Cargo.lock"),
        })
    );
    clear_pending_diagnostics();
    let result = ValkyrieCompiler::default()
        .compile_source_input_to_program_with_host_bindings(
            &CompilerSourceInput::application(groups),
            &providers,
            &gated,
            &plan.compile_arch_key,
        )
        .and_then(|_| HirError::reject_pending_errors());
    if let Err(error) = result {
        for diagnostic in take_pending_diagnostics().diagnostics {
            eprintln!("{diagnostic:?}");
        }
        return Err(format!("{error:?}"));
    }
    println!("checked");
    Ok(())
}
