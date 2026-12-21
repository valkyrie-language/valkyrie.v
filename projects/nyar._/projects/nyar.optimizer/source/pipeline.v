namespace nyar.optimizer;

using nyar.optimizer;

# The current pipeline type intentionally represents only the empty pipeline.
# It has no field for an unsupported pass request to be silently ignored.
structure OptimizationPipeline {}

# Language adapters retain ownership of their IR type. This is the shared
# empty-pipeline execution point used before target emission.
micro optimizer_empty_pipeline() -> OptimizationPipeline {
    return OptimizationPipeline {}
}

micro optimizer_apply<T>(pipeline: OptimizationPipeline, input: T) -> T {
    return input
}
