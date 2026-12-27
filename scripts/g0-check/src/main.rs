//! Run the pinned compiler's source-to-program phase without requesting an artifact.
use compiler_types::compiler_input::CompilerSourceInput;
use language_valkyrie::compiler::{
    diagnostics::pending::{clear_pending_diagnostics, take_pending_diagnostics},
    hir::lowering::{HirError, ValkyrieCompiler},
};
use package_manager_legion::legion::{
    PlanRequest, plan, resolve_platform_target,
    workspace::{
        compile_source_snapshot,
        planner::{compiler_gated_out_host_providers, compiler_host_provider_bindings},
    },
};
use serde_json::json;
use std::{env, path::PathBuf, process::ExitCode, thread};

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

fn check() -> Result<(), String> {
    let project_dir = PathBuf::from(env::args_os().nth(1).ok_or("missing project directory")?);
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
