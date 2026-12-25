namespace nyar.vm.legend_vm;

using nyar.vm.legend_vm;

[test]
micro closure_retains_observed_edges() {
    let closure: LegendDependencyClosure<u64> = LegendDependencyClosure { edges: [7, 11, 15] }
    if closure.observes(7) == false { panic("observed edge dropped") }
    if closure.observes(11) == false { panic("observed edge dropped") }
    if closure.observes(15) == false { panic("observed edge dropped") }
    if closure.observes(12) { panic("phantom edge retained") }
}

[test]
micro artifact_carries_dependency_closure() {
    let residual: LegendResidual<u16, [u64]> = LegendResidual { program: 9 as u16, dependencies: [7, 11] }
    let artifact: LegendArtifact<u16, [u64]> = LegendArtifact { residual: 9 as u16, dependencies: [7, 11] }
    let closure: LegendDependencyClosure<u64> = LegendDependencyClosure { edges: artifact.dependency_closure() }
    if closure.observes(7) == false || closure.observes(11) == false { panic("artifact closure lost edges") }
    if residual.program != 9 { panic("residual program lost") }
}
