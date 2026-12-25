namespace std.data.text;

using std.types::{Option};

# The builder defines the structural key and checks its build options.
# Results eligible for reuse cannot depend on an old absolute position.
trait BuilderCache<StructuralKey, Result> {
    micro lookup_builder_result(self, key: StructuralKey) -> Option<Result>
    micro store_builder_result(mut self, key: StructuralKey, result: Result) -> unit
}
