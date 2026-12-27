namespace nyar.language.valkyrie.test;

using nyar;
using nyar.language.valkyrie;
using nyar.language.valkyrie.mir;

micro operator_foundation() -> ValkyrieSourceUnit {
    return ValkyrieSourceUnit { package_name: "std", path: "source/primitive.v", source: r"""namespace std.primitive;
[primitive(integer.signed(32))] structure i32 {}
[primitive(integer.signed(64))] structure i64 {}
[primitive(integer.unsigned(32))] structure u32 {}
[primitive(integer.unsigned(64))] structure u64 {}
[primitive(logic.boolean())] structure bool {}
[primitive(core.unit_value())] structure unit {}
[primitive(core.null_value())] structure null {}
""" }
}

micro operator_text() -> ValkyrieSourceUnit {
    return ValkyrieSourceUnit { package_name: "std", path: "source/text.v", source: r"namespace std.text; [primitive(text.utf8_value())] structure utf8 {}" }
}

micro operator_fixture(source: utf8) -> ValkyrieCompileResult {
    return valkyrie_run_frontend([ValkyrieSourceUnit { package_name: "sample", path: "source/main.v", source: source },
        operator_foundation(), operator_text()])
}

micro collection_operator_fixture(source: utf8) -> ValkyrieCompileResult {
    return valkyrie_run_frontend([ValkyrieSourceUnit { package_name: "std", path: "source/collection.v", source: source },
        operator_foundation(), operator_text()])
}

micro array_operator_fixture(source: utf8) -> ValkyrieCompileResult {
    return valkyrie_run_frontend([ValkyrieSourceUnit { package_name: "sample", path: "source/main.v", source: source },
        operator_foundation(), operator_text(),
        ValkyrieSourceUnit { package_name: "std", path: "source/array.v", source: r"namespace std.collection; class Array<T> {}" }])
}

micro iterator_operator_fixture(source: utf8, package_name: utf8) -> ValkyrieCompileResult {
    return iterator_result_fixture(source, package_name, r"namespace std.types; unite Option<T> { None, [constructor] Some { value:T } }")
}

micro iterator_result_fixture(source: utf8, package_name: utf8, definition: utf8) -> ValkyrieCompileResult {
    let protocol: ValkyrieSourceUnit = ValkyrieSourceUnit { package_name: "std", path: "source/iterator.v", source: r"""namespace std.iterator;
using std.types::{Option, Some, None};
trait IntoIterator { type Item; type Iter; micro into_iterator(self): Self::Iter }
trait Iterator { type Item; micro next(mut self): Option<Item> { return None } }
""" }
    let option: ValkyrieSourceUnit = ValkyrieSourceUnit { package_name: "std", path: "source/types.v", source: definition }
    let app: ValkyrieSourceUnit = ValkyrieSourceUnit { package_name: package_name, path: "source/main.v", source: source }
    let edge: ValkyriePackageEdge = ValkyriePackageEdge { from_id: package_name, local_name: "std", to_id: "std" }
    return valkyrie_run_frontend_with_graph([app, protocol, option, operator_foundation()],
        [package_name, "std", "std", "std"], [edge], false)
}

# The dependency also defines Cursor. A caller argument must not resolve
# against that declaration, nor grant the dependency access to app.Cursor.
micro instance_binding_fixture(body: utf8) -> ValkyrieCompileResult {
    let app: ValkyrieSourceUnit = ValkyrieSourceUnit { package_name: "app", path: "main.v",
        source: r"namespace app; using dep.{forward}; structure Marker {} structure Cursor {} micro run(x:Cursor)->Cursor{return forward(x)}" }
    let dep: ValkyrieSourceUnit = ValkyrieSourceUnit { package_name: "dep", path: "library.v",
        source: r"namespace dep; structure Cursor {} micro forward<T>(x:T)->T{" ++ body ++ r"}" }
    let edge: ValkyriePackageEdge = ValkyriePackageEdge { from_id: "app", local_name: "dep", to_id: "dep" }
    return valkyrie_run_frontend_with_graph([app, dep], ["app", "dep"], [edge], false)
}

micro package_operator_fixture(source: utf8, reverse: bool) -> ValkyrieCompileResult {
    let app: ValkyrieSourceUnit = ValkyrieSourceUnit { package_name: "app", path: "main.v", source: source }
    let first: ValkyrieSourceUnit = ValkyrieSourceUnit { package_name: "math", path: "main.v",
        source: r"namespace math; class Value {} micro pick(x:i64)->i64{return x}" }
    let second: ValkyrieSourceUnit = ValkyrieSourceUnit { package_name: "math", path: "main.v",
        source: r"namespace math; class Value {} micro pick(x:bool)->bool{return x}" }
    let edges: [ValkyriePackageEdge] = [
        ValkyriePackageEdge { from_id: "app", local_name: "old", to_id: "v1" },
        ValkyriePackageEdge { from_id: "app", local_name: "newer", to_id: "v2" },
        ValkyriePackageEdge { from_id: "app", local_name: "std", to_id: "base" },
        ValkyriePackageEdge { from_id: "v1", local_name: "std", to_id: "base" },
        ValkyriePackageEdge { from_id: "v2", local_name: "std", to_id: "base" }
    ]
    if reverse { return valkyrie_run_frontend_with_graph([app, second, first, operator_foundation()], ["app", "v2", "v1", "base"], edges, false) }
    return valkyrie_run_frontend_with_graph([app, first, second, operator_foundation()], ["app", "v1", "v2", "base"], edges, false)
}

micro valkyrie_operator_probe() -> i64 {
    let positive: ValkyrieCompileResult = operator_fixture(r"""namespace sample;
structure Value { n: i64 }
imply Value {
    infix `++`(self, other: Value): Value { return other }
    prefix `-`(self): Value { return self }
}
micro combine(a: Value, b: Value) -> Value { return a ++ b }
micro explicit(a: Value, b: Value) -> Value { return a.`++`(b) }
micro negate(a: Value) -> Value { return -a }
""")
    if !positive.success { return -1 }
    let mut target: i64 = -1
    let mut count: i64 = 0
    let mut index: usize = 0
    while index < positive.mir_modules⁅0⁆.functions.length() {
        let function: MirFunction = positive.mir_modules⁅0⁆.functions⁅index⁆
        if function.name == "combine" || function.name == "explicit" {
            let block: MirBlock = function.blocks⁅0⁆
            let mut step: usize = 0
            while step < block.instructions.length() {
                match block.instructions⁅step⁆.kind {
                    case InvokeDirect { declaration, arguments }:
                        if arguments.length() != 2 || (target >= 0 && target != declaration.index as i64) { return -2 }
                        target = declaration.index as i64
                        count = count + 1
                    else:
                        ()
                }
                step = step + 1
            }
        }
        index = index + 1
    }
    if count != 2 { return -3 }
    if operator_fixture(r"""namespace sample;
micro missing(a: i64, b: i64) -> i64 { return a + b }
""").success { return -4 }
    if operator_fixture(r"""namespace sample;
structure Value { n: i64 }
imply Value { micro `++`(self, other: Value) -> Value { return self } }
micro wrong(a: Value, b: Value) -> Value { return a ++ b }
""").success { return -5 }
    if operator_fixture(r"""namespace sample;
structure Value { target: i64 }
imply i64 { prefix `-`(self): i64 { return self } }
micro wrong(a: Value) -> i64 { return -a }
""").success { return -6 }
    if !operator_fixture(r"""namespace sample;
imply i64 { infix `==`(self, other: i64): i64 { return other } }
micro choose(a: i64) -> i64 { match a { case 1: return 2 else: return 3 } }
""").success { return -7 }
    let update: ValkyrieCompileResult = operator_fixture(r"""namespace sample;
structure Value { n: i64 }
class Bag { item: Value }
imply Value { infix `+=`(mut self, other: i64): unit { self.n = other } }
imply Bag {
    suffix `[ ]`(self, index: i64): Value { return self.item }
    suffix `[ ]=`(mut self, index: i64, value: Value): unit { self.item = value }
}
micro holder(bag: Bag) -> Bag { return bag }
micro key() -> i64 { return 1 }
micro amount() -> i64 { return 2 }
micro change(bag: Bag) -> unit { holder(bag)[key()] += amount() }
micro write(bag: Bag, value: Value) -> unit { holder(bag)[key()] = value }
micro local(a: Value) -> Value { let mut out: Value = a; out += 1; return out }
""")
    if !update.success { return -8 }
    let module: MirModule = update.mir_modules⁅0⁆
    let mut order: utf8 = ""
    index = 0
    while index < module.functions.length() {
        let function: MirFunction = module.functions⁅index⁆
        if function.name == "change" || function.name == "write" || function.name == "local" {
            let block: MirBlock = function.blocks⁅0⁆
            let mut step: usize = 0
            while step < block.instructions.length() {
                match block.instructions⁅step⁆.kind {
                    case InvokeDirect { declaration, arguments }:
                        let mut callee: usize = 0
                        while callee < module.functions.length() {
                            if module.functions⁅callee⁆.declaration.index == declaration.index {
                                order = order ++ module.functions⁅callee⁆.name ++ ";"
                            }
                            callee = callee + 1
                        }
                    else:
                        ()
                }
                step = step + 1
            }
        }
        index = index + 1
    }
    if order != "holder;key;[ ];amount;+=;holder;key;[ ]=;+=;" { return -9 }
    if !operator_fixture(r"""namespace sample;
micro choose(a: i64) -> i64 { match a { case 1: return 2 else: return 3 } }
""").success { return -10 }
    if operator_fixture(r"namespace sample; micro same(a:i64, b:i64):bool { return a == b }").success { return -10 }
    if operator_fixture(r"""namespace sample;
imply i64 { infix `+`(self, rhs: i64): i64 { return rhs } }
micro wrong() -> unit { let mut n: i64 = 1; n += 2 }
""").success { return -11 }
    if !operator_fixture(r"""namespace sample;
micro identity<T>(x: T) -> T { return x }
micro pick(value: i64) -> i64 { return identity(value) }
""").success { return -12 }
    let generic: ValkyrieCompileResult = operator_fixture(r"""namespace sample;
structure Box { value: i64 }
imply Box { infix `++`<T>(self, rhs: T): T { return rhs } }
micro f(a: Box, b: i64) -> i64 { return a ++ b }
micro g(a: Box, b: i64) -> i64 { return a.`++`(b) }
""")
    if !generic.success || generic.stats.specialization_instances != 1 || generic.stats.specialization_reused != 1 { return -13 }
    if generic.instances.length() != 1 { return -182 }
    let selected: ValkyrieSpecializationRecord = generic.instances⁅0⁆
    if selected.key.receiver_type.is_none() || selected.key.argument_types.length() != 1 { return -183 }
    let mut calls: usize = 0
    let mut function_slot: usize = 0
    while function_slot < generic.mir_modules⁅0⁆.functions.length() {
        let caller: MirFunction = generic.mir_modules⁅0⁆.functions⁅function_slot⁆
        if caller.params.length() != 2 || caller.params⁅0⁆.ty.value != selected.key.receiver_type.unwrap().value
            || caller.params⁅1⁆.ty.value != selected.key.argument_types⁅0⁆.value { return -184 }
        let mut instruction_slot: usize = 0
        while instruction_slot < caller.blocks⁅0⁆.instructions.length() {
            match caller.blocks⁅0⁆.instructions⁅instruction_slot⁆.kind {
                case InvokeDirect { declaration, arguments }:
                    if declaration.index != selected.body.index || arguments.length() != 2 { return -185 }
                    calls = calls + 1
                else: ()
            }
            instruction_slot = instruction_slot + 1
        }
        function_slot = function_slot + 1
    }
    if calls != 2 { return -186 }
    if operator_fixture(r"""namespace sample;
structure Box { value: i64 }
imply Box { infix `++`(self: i64, rhs: Box): Box { return rhs } }
micro wrong(a: Box, b: Box) -> Box { return a ++ b }
""").success { return -14 }
    let constrained: utf8 = r"""namespace sample;
trait Marker { micro item(self) -> i64 }
structure Box { value: i64 }
imply Box { infix `++`<T>(self, rhs: T): T where T: Marker { return rhs } }
micro call(a: Box, b: i64) -> i64 { return a ++ b }
"""
    let implementation: utf8 = r"""imply i64: Marker { micro item(self) -> i64 { return self } }
"""
    let absent: ValkyrieCompileResult = operator_fixture(constrained)
    if absent.success || absent.error.code != "valkyrie.typecheck.unsatisfied_constraint" { return -15 }
    if !operator_fixture(constrained ++ implementation).success { return -16 }
    let ambiguous: ValkyrieCompileResult = operator_fixture(constrained ++ implementation ++ implementation)
    if ambiguous.success || ambiguous.error.code != "valkyrie.typecheck.ambiguous_constraint" { return -17 }
    let arrays: ValkyrieCompileResult = collection_operator_fixture(r"""namespace std.collection;
class Array<T> { }
type A = [i64];
imply Array<T> { infix `++`(self, rhs: [T]): [T] { return rhs } }
micro fixed(a: [i64], b: [i64]) -> [i64] { return a ++ b }
micro alias(a: A, b: A) -> A { return a.`++`(b) }
micro nominal(a: Array<i64>, b: Array<i64>) -> Array<i64> { return a ++ b }
""")
    if !arrays.success || arrays.stats.specialization_instances != 1 || arrays.stats.specialization_reused != 2 { return -18 }
    let associated: ValkyrieCompileResult = operator_fixture(r"""namespace sample;
trait Key { micro hash_value(self) -> i64 }
trait Mark { micro marked(self) -> i64 }
type Bound = sample::Key;
imply utf8: Key { micro hash_value(self) -> i64 { return 0 } }
imply utf8: Mark { micro marked(self) -> i64 { return 0 } }
class Vessel<N> { }
imply Vessel<N> { micro start(): Self where N: Bound & Mark { return Self {} } }
micro run() -> Vessel<utf8> { let mut item: Vessel<utf8> = Vessel::start()
return item }
""")
    if !associated.success || associated.stats.specialization_instances != 1 { return -19 }
    let projected: ValkyrieCompileResult = operator_fixture(r"""namespace sample;
class Product<A, B> { }
class Stamp<K, V> { }
imply Stamp<K, V> { micro stamp(): Product<V, K> { return Product {} } }
micro run() -> Product<utf8, i64> { return Stamp::stamp() }
""")
    if !projected.success || projected.stats.specialization_instances != 1 { return -20 }
    let variants: ValkyrieCompileResult = valkyrie_run_frontend([
        ValkyrieSourceUnit { package_name: "sample", path: "source/item.v", source: r"""namespace item;
unite Slot<T> { Empty, Filled { value: T } }
type Vacant = Slot<utf8>;
""" },
        ValkyrieSourceUnit { package_name: "sample", path: "source/main.v", source: r"""namespace sample;
using item::{Empty, Vacant};
micro run() -> Vacant { return Empty }
""" }, operator_foundation(), operator_text()
    ])
    if !variants.success { return -21 }
    let bare: utf8 = r"""namespace sample;
unite Slot<T> { Empty, Filled { value: T } }
class Other<T> { }
"""
    if !operator_fixture(bare ++ "micro run() -> Slot<utf8> \{ return Empty \}").success { return -22 }
    if operator_fixture(bare ++ "micro run() -> Other<utf8> \{ return Empty \}").success { return -23 }
    let unbound: ValkyrieCompileResult = operator_fixture(bare ++ "micro run() -> unit \{ let item = Empty \}")
    if unbound.success || unbound.error.code != "valkyrie.typecheck.variant_generic_infer" { return -24 }
    if operator_fixture(bare ++ "micro run() -> Slot<utf8, utf8> \{ return Empty \}").success { return -25 }
    let contextual: ValkyrieCompileResult = operator_fixture(r"""namespace sample;
imply i32 { prefix `-`(self): Self { return self } }
imply i64 { prefix `-`(self): Self { return self } }
micro narrow() -> i32 { return -1 }
micro wide() -> i64 { return -1 }
""")
    if !contextual.success { return -26 }
    if operator_fixture(r"""namespace sample;
imply i64 { prefix `-`(self): Self { return self } }
micro missing() -> i32 { return -1 }
""").success { return -27 }
    if !operator_fixture(r"""namespace sample;
imply i64 { prefix `-`(self): i32 { return 42 } }
micro different() -> i32 { return -1 }
""").success { return -28 }
    let chain: ValkyrieCompileResult = collection_operator_fixture(r"""namespace std.collection;
type usize = u64;
unite Option<T> { None, [constructor] Some { value: T } }
class Array<T> {}
trait IntoIterator { type Item; type Iter; micro into_iterator(self) -> Iter }
structure ArrayIterator<T> { }
imply Array<T>: IntoIterator {
    type Item = T;
    type Iter = ArrayIterator<T>;
    micro into_iterator(self) -> ArrayIterator<T> { return ArrayIterator {} }
}
structure SkipIterator<T,I> { _iter: I, _count: usize, _skipped: usize, _peek: Option<T>, _peeked: bool }
trait Iterator {
    type Item;
    micro skip(self, count: usize) -> SkipIterator<Item, Self> {
        return SkipIterator { _iter: self, _count: count, _skipped: 0, _peek: None, _peeked: false }
    }
}
imply ArrayIterator<T>: Iterator { type Item = T; }
imply SkipIterator<T,I>: Iterator { type Item = T; }
micro collect_array<I,T>(self: I) -> [T] where I: Iterator<Item = T> { return [] }
micro run(args: [utf8]) -> [utf8] { return args.into_iterator().skip(1).collect_array() }
""")
    if !chain.success || chain.stats.specialization_instances != 3 { return -29 }
    if chain.mir_modules⁅0⁆.functions.length() != 1 || chain.mir_modules⁅0⁆.functions⁅0⁆.name != "run" { return -30 }
    let mut skip_target: i64 = -1
    let mut module_index: usize = 1
    while module_index < chain.mir_modules.length() {
        let functions: [MirFunction] = chain.mir_modules⁅module_index⁆.functions
        let mut function_index: usize = 0
        while function_index < functions.length() {
            let instance: MirFunction = functions⁅function_index⁆
            if instance.name == "skip" {
                if instance.blocks.length() == 0 || instance.params.length() != 2 { return -31 }
                skip_target = instance.declaration.index as i64
            }
            function_index = function_index + 1
        }
        module_index = module_index + 1
    }
    let calls: MirBlock = chain.mir_modules⁅0⁆.functions⁅0⁆.blocks⁅0⁆
    let mut step: usize = 0
    let mut invokes: i64 = 0
    while step < calls.instructions.length() {
        match calls.instructions⁅step⁆.kind {
            case InvokeDirect { declaration, arguments }:
                if declaration.index as i64 == skip_target && arguments.length() == 2 { invokes = invokes + 1 }
            else: ()
        }
        step = step + 1
    }
    if invokes != 1 { return -32 }
    let shell: utf8 = r"""namespace sample;
class C<T> {}
trait Source { type Item; micro wrap(self, x: Item) -> Item { return x } }
"""
    let source_impl: utf8 = r"""imply C<T>: Source { type Item = T; }
"""
    let invoke: utf8 = r"""micro run(c: C<utf8>, x: utf8) -> utf8 { return c.wrap(x) }"""
    if operator_fixture(shell ++ invoke).success { return -33 }
    if operator_fixture(shell ++ source_impl ++ source_impl ++ invoke).success { return -34 }
    if operator_fixture(shell ++ r"imply C<T>: Source {}" ++ invoke).success { return -35 }
    if operator_fixture(shell ++ r"imply C<i64>: Source { type Item = utf8; }" ++ invoke).success { return -36 }
    if operator_fixture(r"""namespace sample;
class C<T> {}
trait Source { type Item; micro wrap(self, x: Item) -> Item }
""" ++ source_impl ++ invoke).success { return -37 }
    if !operator_fixture(r"""namespace sample;
class C<T> {}
trait Source { type Item; micro wrap(self, x: Item) -> Item { return self } }
imply C<T>: Source { type Item = T; micro wrap(self, x: T) -> T { return x } }
""" ++ invoke).success { return -38 }
    if !operator_fixture(r"""namespace sample;
unite Value { X, Y }
imply Value { infix `++`(self, rhs: Value): Value { return rhs } }
micro implicit(x: Value) -> Value { return X ++ x }
micro explicit(x: Value) -> Value { return X.`++`(x) }
""").success { return -39 }
    if !operator_fixture(r"""namespace sample;
enums Value { X, Y }
imply Value { infix `++`(self, rhs: Value): Value { return rhs } }
micro implicit(x: Value) -> Value { return Value.X ++ x }
micro explicit(x: Value) -> Value { return Value.X.`++`(x) }
""").success { return -40 }
    let abstract_op: utf8 = r"""namespace sample;
class Value {}
imply Value { infix `++`(self, rhs: Value): Value }
"""
    if operator_fixture(abstract_op ++ r"micro f(x: Value) -> Value { return x ++ x }").success { return -41 }
    if operator_fixture(abstract_op ++ r"micro f(x: Value) -> Value { return x.`++`(x) }").success { return -42 }
    let concrete: utf8 = r"""namespace sample;
class Value<T> {}
imply Value<i64> { infix `++`(self, rhs: Self): Self { return rhs } }
"""
    if !operator_fixture(concrete ++ r"micro f(x: Value<i64>) -> Value<i64> { return x ++ x }").success { return -43 }
    if operator_fixture(concrete ++ r"micro f(x: Value<utf8>) -> Value<utf8> { return x ++ x }").success { return -44 }
    if operator_fixture(concrete ++ r"micro f(x: Value<utf8>) -> Value<utf8> { return x.`++`(x) }").success { return -45 }
    let unclosed: utf8 = r"""namespace sample;
trait Source { micro direct() -> i64 { return 1 } }
"""
    if operator_fixture(unclosed ++ r"micro f() -> i64 { return direct() }").success { return -46 }
    if operator_fixture(unclosed ++ r"micro f() -> i64 { return Source::direct() }").success { return -47 }
    if operator_fixture(r"""namespace sample;
class C {}
trait Source { micro direct(self) -> i64 { return 1 } }
imply C: Source { micro direct(self) -> i64 }
micro run(c: C) -> i64 { return c.direct() }
""").success { return -48 }
    let malformed: utf8 = r"""namespace sample;
class Value {}
"""
    if operator_fixture(malformed ++ r"imply Value { infix `++`(rhs: Value, self): Self { return self } } micro f(x: Value) -> Value { return x ++ x }").success { return -49 }
    if operator_fixture(malformed ++ r"imply Value { infix `++`(self): Self { return self } } micro f(x: Value) -> Value { return x.`++`() }").success { return -50 }
    if operator_fixture(malformed ++ r"imply Value { micro `++`(self): Self { return self } } micro f(x: Value) -> Value { return x.`++` }").success { return -51 }
    let inherited_op: ValkyrieCompileResult = operator_fixture(r"""namespace sample;
class Value {}
trait Join { infix `++`(self, rhs: Self): Self { return rhs } }
imply Value: Join {}
micro f(x: Value) -> Value { return x ++ x }
micro g(x: Value) -> Value { return x.`++`(x) }
""")
    if !inherited_op.success || inherited_op.stats.specialization_instances != 1 || inherited_op.stats.specialization_reused != 1 { return -52 }
    let nested: utf8 = r"""namespace sample;
imply u32 { infix `++`(self, rhs: Self): Self { return rhs } }
"""
    if !operator_fixture(nested ++ r"micro f(n: u32) -> u32 { let x: u32 = 64 ++ 4 ++ 20 ++ n; return x }").success { return -53 }
    if !operator_fixture(nested ++ r"micro f(n: u32) -> u32 { let x: u32 = 64.`++`(4).`++`(n); return x }").success { return -54 }
    if operator_fixture(nested ++ r"micro f(n: u32) -> u32 { let x: u32 = 64i64 ++ 4 ++ n; return x }").success { return -55 }
    let external: ValkyrieCompileResult = operator_fixture(r"""namespace sample;
[c("sample", "transform")]
private micro transform(value: i64): i64
micro f(n: i64) -> i64 { return transform(n) }
""")
    if !external.success || external.mir_modules⁅0⁆.functions.length() != 2 { return -56 }
    let imported: MirFunction = external.mir_modules⁅0⁆.functions⁅0⁆
    if imported.implementation.c_import().is_none() || imported.entry_block.is_some() { return -57 }
    let provider_check: i64 = provider_binding_probe()
    if provider_check != 42 { return provider_check }
    let constrained: utf8 = nested ++ r"imply i64 { infix `++`(self, rhs: Self): Self { return rhs } } "
    if !operator_fixture(constrained ++ r"micro f(n: u32) -> u32 { let x = 7 ++ n; return x }").success { return -60 }
    if !operator_fixture(constrained ++ r"micro f(n: u32) -> u32 { let x = 7.`++`(n); return x }").success { return -61 }
    if operator_fixture(constrained ++ r"micro f(n: u32) -> u32 { let x = 7i64 ++ n; return x }").success { return -62 }
    if !operator_fixture(r"""namespace sample;
class Result<T> {}
class Cache<Token, State, Result> {}
imply Cache<Token, State, Result> { micro lookup(self, x: i64) -> i64 { return x } }
micro run(c: Cache<i64,i64,i64>) -> i64 { return c.lookup(1) }
""").success { return -63 }
    let unary: utf8 = r"namespace sample; imply i64 { prefix `-`(self): Self { return self } } "
    if !operator_fixture(unary ++ r"micro f(a: i64) -> i64 { return a.`-`() }").success { return -64 }
    if operator_fixture(unary ++ r"micro f(a: i64) -> i64 { return a.`-`(a) }").success { return -65 }
    if operator_fixture(unary ++ r"micro f(a: i64) -> i64 { return a.`-` }").success { return -66 }
    let contract: utf8 = r"namespace sample; [host_contract] micro read(item: i64): i64 "
    let invoke: utf8 = r"micro f(a: i64) -> i64 { return read(a) }"
    let missing: ValkyrieCompileResult = operator_fixture(contract ++ invoke)
    if !missing.success || missing.provider_candidates.length() != 0 || !invokes_only_contracts(missing, 1, 1) { return -67 }
    let providers: utf8 = r"""
[host_provider(sample::read)] private micro first(item: i64): i64 { return item }
[host_provider(sample::read)] private micro second(item: i64): i64 { return item }
"""
    let conflict: ValkyrieCompileResult = operator_fixture(contract ++ providers ++ invoke)
    if !conflict.success || conflict.provider_candidates.length() != 2 || !invokes_only_contracts(conflict, 1, 1) { return -68 }
    if conflict.provider_candidates⁅0⁆.contract_id.index != conflict.provider_candidates⁅1⁆.contract_id.index
        || conflict.provider_candidates⁅0⁆.implementation_id.index == conflict.provider_candidates⁅1⁆.implementation_id.index { return -167 }
    if !operator_fixture(contract ++ providers ++ r"micro f(a: i64) -> i64 { return a }").success { return -69 }
    let bad_arg: utf8 = r"[host_provider(sample::read)] private micro first(item: utf8): i64 { return 0 } "
    let bad_return: utf8 = r"[host_provider(sample::read)] private micro first(item: i64): bool { return true } "
    if operator_fixture(contract ++ bad_arg ++ invoke).success { return -70 }
    if operator_fixture(contract ++ bad_return ++ invoke).success { return -71 }
    if !operator_fixture(r"namespace sample; imply i64 { prefix `not`(self): Self { return self } } micro f(n: i64) -> i64 { return not n }").success { return -72 }
    if operator_fixture(r"namespace sample; imply i64 { prefix `!`(self): Self { return self } } micro f(n: i64) -> i64 { return not n }").success { return -73 }
    if operator_fixture(unary ++ r"imply i64 { postfix `-`(self): Self { return self } } micro f(n: i64) -> i64 { return n.`-`() }").success { return -74 }
    if operator_fixture(r"namespace sample; imply i64 { prefix `++`(self): Self { return self } } micro f(n: i64) -> i64 { return n.`++`() }").success { return -75 }
    if operator_fixture(r"namespace sample; micro `++`(a:i64,b:i64):i64{return b} micro f(n:i64)->i64{return `++`(n,n)}").success { return -76 }
    if operator_fixture(contract ++ r"[host_provider(sample::read)] private micro first(item: &i64): i64 { return 0 } " ++ invoke).success { return -77 }
    if !operator_fixture(r"namespace sample; imply i64 { prefix `not`(self): Self { return self } } micro f(n:i64)->i64{return n.`not`()}").success { return -78 }
    if !operator_fixture(r"namespace sample; imply i64 { suffix `[ ]`(self,i:i64): Self {return self} } micro f(n:i64)->i64{return n.`[ ]`(1)}").success { return -79 }
    if !operator_fixture(r"""namespace sample;
[host_contract] micro read(x: std.primitive.u64): bool
[host_provider(sample::read)] private micro other(a: u64): bool { return true }
micro f(n: std.primitive.u64) -> bool { return read(n) }
""").success { return -80 }
    if !array_operator_fixture(r"""namespace sample;
[host_contract] micro read<T>(x: [T]): [T]
[host_provider(sample::read)] private micro other<U>(a: [U]): [U] { return a }
micro f(n: [i64]) -> [i64] { return read(n) }
""").success { return -81 }
    if operator_fixture(r"""namespace std.types; unite Option<T> { [constructor] Some {value: T}, None }
micro f(x: i64?) -> Option<i64> {return x}""").success { return -82 }
    if operator_fixture(r"""namespace std.types; unite Option<T> { [constructor] Some {value: T}, None }
micro f(x: Option<i64>) -> i64? {return x}""").success { return -83 }
    if operator_fixture(r"""namespace std.types; unite Option<T> { [constructor] Some {value: T}, None }
micro f(x: i64) -> Option<i64> {return x}""").success { return -84 }
    if !operator_fixture(r"""namespace std.types; unite Option<T> { [constructor] Some {value: T}, None }
micro f(x: i64??) -> i64? {return x}""").success { return -85 }
    if !operator_fixture(r"""namespace std.types; unite Option<T> { [constructor] Some {value: T}, None }
micro f(x: i64) -> Option<i64> {return Some(x)}""").success { return -86 }
    if operator_fixture(r"""namespace std.types; unite Option<T> { [constructor] Some {value: T}, None }
micro f(x: i64) -> Option<i64> {return null}""").success { return -87 }
    if operator_fixture(r"""namespace std.types; unite Option<T> { [constructor] Some {value: T}, None }
imply Option<T> { infix `++`(self, rhs: Self): Self {return rhs} } micro f(x: i64?) -> i64? {return x ++ x}""").success { return -88 }
    if !operator_fixture(r"""namespace std.types; unite Option<T> { [constructor] Some {value: T}, None }
imply Option<T> { infix `++`(self, rhs: Self): Self {return rhs} } micro f(x: Option<i64>) -> Option<i64> {return x ++ x}""").success { return -89 }
    if !operator_fixture(r"""namespace sample; micro id<T>(T: T) -> T { return T } micro run(x: i64) -> i64 { return id(x) }""").success { return -90 }
    if !operator_fixture(r"""namespace sample; micro id<T>(x:T)->T{let T=x;return T} micro run(x:i64)->i64{return id(x)}""").success { return -91 }
    if operator_fixture(r"""namespace sample; type A = A;""").success { return -92 }
    if operator_fixture(r"""namespace sample; type A = B; type B = A;""").success { return -93 }
    if operator_fixture(r"""namespace sample; type A = [A];""").success { return -94 }
    if operator_fixture(r"""namespace sample; type A<T> = A<[T]>;""").success { return -95 }
    if !operator_fixture(r"""namespace sample; type Id<T> = T; micro f(n:Id<Id<i64>>)->i64{return n}""").success { return -96 }
    if !operator_fixture(r"""namespace sample; type Maybe<T> = T?; micro f(n:Maybe<i64>)->i64?{return n}""").success { return -97 }
    let mut chain: utf8 = r"namespace sample; class Box {} imply Box { infix `++`(self, rhs:Self):Self{return rhs} } type A0 = Box; "
    let mut link: i64 = 1
    while link < 256 {
        chain = chain ++ "type A{link} = A{link - 1}; "
        link = link + 1
    }
    if !operator_fixture(chain ++ r"micro f(x:A255)->Box{return x ++ x}").success { return -98 }
    if !operator_fixture(chain ++ r"micro f(x:A255)->Box{return x.`++`(x)}").success { return -99 }
    let versions: utf8 = r"namespace app; using old.{pick}; micro f(x:i64)->i64{return pick(x)} micro g(x:bool)->bool{return newer::pick(x)}"
    if !package_operator_fixture(versions, false).success { return -100 }
    if !package_operator_fixture(versions, true).success { return -101 }
    if package_operator_fixture(r"namespace app; using old.{pick}; micro f(x:bool)->bool{return pick(x)}", false).success { return -102 }
    if package_operator_fixture(r"namespace app; micro f(x:old.Value)->newer.Value{return x}", false).success { return -103 }
    if !package_operator_fixture(r"namespace app; micro f(x:old.Value)->old.Value{return x}", true).success { return -104 }
    let duplicate: ValkyrieCompileResult = operator_fixture(r"namespace sample; micro f(x:i64)->i64{return x} micro f(y:i64)->i64{return y}")
    if duplicate.success || duplicate.error.code != "valkyrie.bind.duplicate_function" { return -105 }
    if !operator_fixture(r"namespace sample; micro f(x:i64)->i64{return x} micro f(y:bool)->bool{return y} micro run(x:i64)->i64{return f(x)}").success { return -106 }
    if !operator_fixture(r"""namespace sample;
[host_contract] micro read(x:i64):i64
[host_contract] micro read(x:bool):bool
[host_provider(sample::read)] private micro a(x:i64):i64{return x}
[host_provider(sample::read)] private micro b(x:bool):bool{return x}
micro run(x:i64)->i64{return read(x)}
""").success { return -107 }
    let child: ValkyrieSourceUnit = ValkyrieSourceUnit { package_name: "a.b", path: "child.v", source: r"namespace a.b.c; using a.b.c; micro f(x:i64)->i64{return x}" }
    let parent: ValkyrieSourceUnit = ValkyrieSourceUnit { package_name: "a", path: "parent.v", source: r"namespace a; micro g(x:i64)->i64{return x}" }
    let edge: ValkyriePackageEdge = ValkyriePackageEdge { from_id: "child", local_name: "a", to_id: "parent" }
    if !valkyrie_run_frontend_with_graph([child, parent, operator_foundation()], ["child", "parent", "base"], [edge,
        ValkyriePackageEdge { from_id: "child", local_name: "std", to_id: "base" },
        ValkyriePackageEdge { from_id: "parent", local_name: "std", to_id: "base" }], false).success { return -110 }
    if operator_fixture(r"namespace sample; infix `++`(self:i64,rhs:i64):i64{return rhs} micro f(x:i64)->i64{return x ++ x}").success { return -111 }
    let base_unit: ValkyrieSourceUnit = ValkyrieSourceUnit { package_name: "std", path: "primitive.v", source: r"""namespace std.primitive;
[primitive(integer.unsigned(64))] structure u64 {}
[primitive(logic.boolean())] structure bool {}
[host_contract] private micro compare(a:u64,b:u64):bool
micro run(x:u64)->bool{return compare(x,x)}
""" }
    let adapter: ValkyrieSourceUnit = ValkyrieSourceUnit { package_name: "std.platform", path: "adapter.v", source: r"""namespace std.platform;
[host_provider(std::primitive::compare)] micro compare_native(a:u64,b:u64):bool{return true}
""" }
    let imported: ValkyriePackageEdge = ValkyriePackageEdge { from_id: "adapter", local_name: "std", to_id: "base" }
    if !valkyrie_run_frontend_with_graph([base_unit, adapter], ["base", "adapter"], [imported], false).success { return -112 }
    if valkyrie_run_frontend_with_graph([base_unit, adapter], ["base", "adapter"], [], false).success { return -113 }
    if !operator_fixture(r"namespace sample; micro id<U>(x:U)->U{return x} micro outer<T>(T:T)->T{return id::<T>(T)} micro run(x:i64)->i64{return outer(x)}").success { return -114 }
    if !operator_fixture(r"namespace sample; micro id<U>(x:U)->U{return x} micro outer<T>(T:T)->T{return id<T>(T)} micro run(x:i64)->i64{return outer(x)}").success { return -115 }
    if operator_fixture(r"namespace sample; micro id<U>(x:U)->U{return x} micro run(x:i64)->bool{return id::<bool>(x)}").success { return -116 }
    if !array_operator_fixture(r"namespace sample; micro slots<T>(n:i64)->[T]{return []} micro make<T>(x:T)->[T]{return slots::<T>(1)} micro run(x:i64)->[i64]{return make(x)}").success { return -117 }
    if operator_fixture(r"namespace sample; micro id<U>(x:U)->U{return x} micro run(x:i64)->i64{return id::<i64,bool>(x)}").success { return -118 }
    if !operator_fixture(r"namespace sample; micro id<U>(x:U)->U{return x} micro id(x:i64)->bool{return true} micro run(x:i64)->i64{return id::<i64>(x)}").success { return -119 }
    let conflict: ValkyrieCompileResult = valkyrie_run_frontend_with_graph([base_unit, adapter], ["same", "same"], [], false)
    if conflict.success || conflict.error.code != "valkyrie.bind.invalid_package_identity" { return -120 }
    if valkyrie_run_frontend_with_graph([base_unit, adapter], ["base"], [], false).success { return -121 }
    if operator_fixture(r"namespace sample; micro plain(x:i64)->i64{return x} micro run(x:i64)->i64{return x.plain()}").success { return -122 }
    if !operator_fixture(r"namespace sample; structure Box{} imply Box {micro pick(self,b:bool)->bool{return b}} trait Source{micro pick(self,x:i64)->i64{return x}} imply Box:Source{} micro run(a:Box,x:i64)->i64{return a.pick(x)}").success { return -123 }
    if operator_fixture(r"namespace sample; structure Box{} imply Box {micro pick(self,x:i64)->i64{return x}} trait Source{micro pick(self,x:i64)->i64{return x}} imply Box:Source{} micro run(a:Box,x:i64)->i64{return a.pick(x)}").error.code != "valkyrie.typecheck.ambiguous_method" { return -124 }
    if operator_fixture(r"namespace sample; structure C{} imply C { micro read(self)->C{return self} } micro run(x:C)->C{return read(x)}").error.code != "valkyrie.typecheck.unresolved_call" { return -125 }
    if !operator_fixture(r"namespace sample; micro pick<T>(self:T,x:T)->T{return x} micro f(x:i64)->i64{return x.pick(0)}").success { return -126 }
    if !operator_fixture(r"namespace sample; structure Box{} imply Box {micro pick(self,b:bool)->bool{return b}} micro pick(self:Box,x:i64)->i64{return x} micro run(a:Box,x:i64)->i64{return a.pick(x)}").success { return -127 }
    if !operator_fixture(r"namespace sample; structure Box{} trait Source{micro pick(self,x:i64)->i64{return x}} imply Box:Source{micro pick(self,b:bool)->bool{return b}} micro run(a:Box,x:i64)->i64{return a.pick(x)}").success { return -128 }
    if operator_fixture(r"namespace sample; structure C{} trait Mark{type Item;} imply C:Mark{type Item=bool;} micro pick<T>(x:T)->T where T:Mark<Item=i64>{return x} micro run(c:C)->C{return pick(c)}").error.code != "valkyrie.typecheck.unsatisfied_constraint" { return -129 }
    if operator_fixture(r"namespace sample; structure C{} trait Mark<P>{} imply C:Mark<bool>{} micro pick<T>(x:T)->T where T:Mark<i64>{return x} micro run(c:C)->C{return pick(c)}").error.code != "valkyrie.typecheck.unsatisfied_constraint" { return -130 }
    if !operator_fixture(r"namespace sample; structure C{} trait Mark<P>{} imply C:Mark<bool>{} micro pick<T>(x:T)->T where T:Mark<bool>{return x} micro run(c:C)->C{return pick(c)}").success { return -131 }
    if !operator_fixture(r"namespace sample; structure C{} trait Mark{} micro pick<T>(x:T)->T where T:Mark{return x} micro pick(x:C)->C{return x} micro run(c:C)->C{return pick(c)}").success { return -132 }
    if operator_fixture(r"namespace sample; structure C{} trait Mark{type Item;} imply C:Mark{type Item=bool;} micro pick<T,U>(x:T,y:U)->U where T:Mark<Item=U>{return y} micro run(c:C,n:i64)->i64{return pick(c,n)}").error.code != "valkyrie.typecheck.unsatisfied_constraint" { return -133 }
    if operator_fixture(r"namespace sample; unite Slot { [constructor] Full {v:i64} } micro run(n:i64)->Slot{return bogus::Slot::Full(n)}").error.code != "valkyrie.typecheck.unresolved_call" { return -134 }
    let extension: ValkyrieSourceUnit = ValkyrieSourceUnit { package_name: "lib", path: "extension.v", source: r"namespace lib; micro read(self:i64)->i64{return self}" }
    let caller: utf8 = r"micro run(x:i64)->i64{return x.read()}"
    let missing_import: ValkyrieSourceUnit = ValkyrieSourceUnit { package_name: "app", path: "main.v", source: "namespace app; " ++ caller }
    let imported_extension: ValkyrieSourceUnit = ValkyrieSourceUnit { package_name: "app", path: "main.v", source: r"namespace app; using lib::{read}; " ++ caller }
    if valkyrie_run_frontend([missing_import, extension, operator_foundation()]).error.code != "valkyrie.typecheck.unresolved_method" { return -135 }
    if !valkyrie_run_frontend([imported_extension, extension, operator_foundation()]).success { return -136 }
    let overloads: utf8 = r"namespace sample; structure C{} trait Mark<P>{} imply C:Mark<bool>{} imply C:Mark<i64>{} "
    if !operator_fixture(overloads ++ r"micro pick<T>(x:T)->T where T:Mark<i64>{return x} micro run(c:C)->C{return pick(c)}").success { return -137 }
    let direct: utf8 = r"namespace sample; structure C{} imply C { infix `++`(self,x:C):Self{return x} } "
    let ambiguous_default: utf8 = direct ++ r"trait A { infix `++`(self,x:Self):Self{return x} } imply C:A{} "
    if operator_fixture(ambiguous_default ++ r"micro run(c:C)->C{return c ++ c}").error.code != "valkyrie.typecheck.ambiguous_method" { return -138 }
    if operator_fixture(ambiguous_default ++ r"micro run(c:C)->C{return c.`++`(c)}").error.code != "valkyrie.typecheck.ambiguous_method" { return -139 }
    let fake_array: utf8 = r"namespace std.collection; class Array<T>{} micro run()->Array<i64>{return []}"
    if operator_fixture(fake_array).success { return -140 }
    if !collection_operator_fixture(fake_array).success { return -141 }
    let iteration: utf8 = r"""namespace sample;
using std.iterator::{IntoIterator, Iterator};
using std.types::{Option, None};
structure Bag<T>{}
structure Cursor{}
imply Bag<i64>: IntoIterator {
    type Item = i64; type Iter = Cursor;
    micro into_iterator(self): Cursor {return Cursor {}}
}
"""
    let valid_loop: utf8 = r"micro run(items:Bag<i64>)->i64{loop x in items {return x} return 0}"
    let default_next: utf8 = r"imply Cursor:Iterator{type Item=i64;} "
    let explicit_next: utf8 = r"imply Cursor:Iterator{type Item=i64; micro next(mut self):Option<i64>{return None}} "
    if !iterator_operator_fixture(iteration ++ explicit_next ++ valid_loop, "sample").success { return -142 }
    if !iterator_operator_fixture(iteration ++ default_next ++ valid_loop, "sample").success { return -143 }
    let other_loop: utf8 = r"micro run(items:Bag<bool>)->i64{loop x in items {return x} return 0}"
    if iterator_operator_fixture(iteration ++ explicit_next ++ other_loop, "sample").error.code != "valkyrie.typecheck.for_in_protocol_unsatisfied" { return -144 }
    let unrelated_next: utf8 = r"imply Cursor{micro next(mut self):Option<i64>{return None}} "
    if iterator_operator_fixture(iteration ++ unrelated_next ++ valid_loop, "sample").error.code != "valkyrie.typecheck.for_in_protocol_unsatisfied" { return -145 }
    if iterator_operator_fixture(iteration ++ default_next ++ default_next ++ valid_loop, "sample").error.code != "valkyrie.typecheck.for_in_protocol_unsatisfied" { return -146 }
    let wrong_item: utf8 = r"imply Cursor:Iterator{type Item=bool; micro next(mut self):Option<bool>{return None}} "
    let ignore_item: utf8 = r"micro run(items:Bag<i64>)->i64{loop x in items {return 1} return 0}"
    if iterator_operator_fixture(iteration ++ wrong_item ++ ignore_item, "sample").error.code != "valkyrie.typecheck.for_in_protocol_unsatisfied" { return -211 }
    let constant_payload: utf8 = r"namespace std.types; unite Option<T> { None, [constructor] Some { value:i64 } }"
    if iterator_result_fixture(iteration ++ explicit_next ++ ignore_item, "sample", constant_payload).error.code != "valkyrie.typecheck.for_in_protocol_unsatisfied" { return -212 }
    let reversed: utf8 = r"namespace std.types; unite Option<T> { Some { value:T }, None }"
    if !iterator_result_fixture(iteration ++ explicit_next ++ valid_loop, "sample", reversed).success { return -213 }
    let transfer: ValkyrieCompileResult = instance_binding_fixture("return x")
    if !transfer.success || transfer.instances.length() != 1 { return -147 }
    if transfer.parsed_modules.length() != 2 || transfer.hir_modules.length() != 3
        || transfer.hir_modules⁅2⁆.source_index != 1 || transfer.hir_modules⁅2⁆.imports.length() != 0
        || transfer.hir_modules⁅2⁆.structures.length() != 0 { return -191 }
    let expected: u32 = transfer.hir_modules⁅0⁆.structures⁅1⁆.declaration.value
    if expected == transfer.hir_modules⁅1⁆.structures⁅0⁆.declaration.value { return -148 }
    let body: usize = transfer.instances⁅0⁆.body.index
    let mut found_hir: bool = false
    let mut found_mir: bool = false
    let mut m: usize = 0
    while m < transfer.hir_modules.length() {
        let mut f: usize = 0
        while f < transfer.hir_modules⁅m⁆.functions.length() {
            if transfer.hir_modules⁅m⁆.functions⁅f⁆.declaration.index == body {
                let input: usize = transfer.hir_modules⁅m⁆.functions⁅f⁆.params⁅0⁆.ty.value as usize
                let output: usize = transfer.hir_modules⁅m⁆.functions⁅f⁆.return_type.value as usize
                if input != output || transfer.hir_modules⁅m⁆.types.records⁅input⁆.declaration.value != expected { return -149 }
                found_hir = true
            }
            f = f + 1
        }
        m = m + 1
    }
    m = 0
    while m < transfer.mir_modules.length() {
        let mut f: usize = 0
        while f < transfer.mir_modules⁅m⁆.functions.length() {
            let method: MirFunction = transfer.mir_modules⁅m⁆.functions⁅f⁆
            if method.declaration.index == body {
                let input: usize = method.params⁅0⁆.ty.value as usize
                if input != method.return_type.value as usize || transfer.mir_modules⁅m⁆.type_table.records⁅input⁆.declaration.value != expected { return -150 }
                if transfer.instances⁅0⁆.key.argument_types⁅0⁆.value as usize != input { return -187 }
                found_mir = true
            }
            f = f + 1
        }
        m = m + 1
    }
    if !found_hir || !found_mir { return -151 }
    if instance_binding_fixture("let y:app.Cursor = x; return y").error.code != "valkyrie.typecheck.unknown_type" { return -152 }
    let wrong: ValkyrieCompileResult = instance_binding_fixture("let y:Cursor = x; return y")
    if wrong.error.code != "valkyrie.typecheck.initialization_mismatch" { return -153 }
    if wrong.error.package_id != "dep" || wrong.error.path != "library.v" || wrong.instances.length() != 0
        || wrong.hir_modules.length() != 0 || wrong.mir_modules.length() != 0 { return -192 }
    if !operator_fixture(r"namespace sample; micro id<T>(x:T)->T{return x} micro run(x:[i64])->[i64]{return id(x)}").success { return -154 }
    let projected_type: utf8 = r"namespace sample; class Box<T>{v:T} micro as_box<X>(x:X)->Box<i64>{return x} "
    if !operator_fixture(projected_type ++ r"micro f(x:Box<i64>)->Box<i64>{return as_box(x)}").success { return -155 }
    if operator_fixture(projected_type ++ r"micro f(x:Box<bool>)->Box<i64>{return as_box(x)}").error.code != "valkyrie.typecheck.return_mismatch" { return -156 }
    let permission: utf8 = r"namespace sample; micro as_ref<X>(x:X)->◆i64{return x} "
    if !operator_fixture(permission ++ r"micro f(x:◆i64)->◆i64{return as_ref(x)}").success { return -157 }
    if operator_fixture(permission ++ r"micro f(x:◇i64)->◆i64{return as_ref(x)}").error.code != "valkyrie.typecheck.return_mismatch" { return -158 }
    return projection_binding_probe()
}

# These fixtures call only contracts. Inspect the actual MIR target rather
# than inferring what was invoked from a successful compile or a symbol name.
micro invokes_only_contracts(result: ValkyrieCompileResult, contracts: usize, calls: usize) -> bool {
    let mut signatures: usize = 0
    let mut invocations: usize = 0
    let mut m: usize = 0
    while m < result.mir_modules.length() {
        let mut f: usize = 0
        while f < result.mir_modules⁅m⁆.functions.length() {
            let method: MirFunction = result.mir_modules⁅m⁆.functions⁅f⁆
            if method.implementation.is_contract() {
                if method.entry_block.is_some() || method.implementation.c_import().is_some() { return false }
                signatures = signatures + 1
            }
            let mut b: usize = 0
            while b < method.blocks.length() {
                let block: MirBlock = method.blocks⁅b⁆
                let mut i: usize = 0
                while i < block.instructions.length() {
                    match block.instructions⁅i⁆.kind {
                        case InvokeDirect { declaration, arguments }:
                            if !contract_target_present(result, declaration.index) { return false }
                            invocations = invocations + 1
                        else: ()
                    }
                    i = i + 1
                }
                b = b + 1
            }
            f = f + 1
        }
        m = m + 1
    }
    return signatures == contracts && invocations == calls
}

micro contract_target_present(result: ValkyrieCompileResult, target: usize) -> bool {
    let mut m: usize = 0
    while m < result.mir_modules.length() {
        let mut f: usize = 0
        while f < result.mir_modules⁅m⁆.functions.length() {
            let method: MirFunction = result.mir_modules⁅m⁆.functions⁅f⁆
            if method.declaration.index == target { return method.implementation.is_contract() }
            f = f + 1
        }
        m = m + 1
    }
    return false
}

micro provider_session_probe() -> i64 {
    let mut session: NyarSession = nyar_session_empty()
    let store: ValkyrieCheckStore = ValkyrieCheckStore::new()
    if !valkyrie_register_frontend(session, store) { return -170 }
    let source: utf8 = r"""namespace app;
[host_contract] micro pass<T>(x:T):T
[host_provider(app::pass)] private micro a<P>(x:P):P{return x}
[host_provider(app::pass)] private micro b<Q>(x:Q):Q{return x}
[host_contract] micro read(x:i64):i64
[host_provider(app::read)] private micro c(x:i64):i64{return x}
[host_provider(app::read)] private micro d(x:i64):i64{return x}
[host_contract] micro unused(x:i64):i64
[host_provider(app::unused)] private micro broken(x:i64):i64{return missing}
[export] micro run(x:i64):i64 { return pass(read(pass(x))) }
"""
    let input: SessionInput = SessionInput {
        link_sources: [],
        revision: session.next_revision(), demand: LibraryExports, packages: ["app", "std"],
        edges: [SessionEdge { from_package: "app", local_name: "std", to_package: "std" }],
        sources: [SessionSource { file: SessionFileId { package_id: "app", path: "app.v" }, version: 1, text: source },
            SessionSource { file: SessionFileId { package_id: "std", path: "primitive.v" }, version: 1, text: operator_foundation().source }],
        options: [SessionOption { name: "package_name.app", value: "app" }, SessionOption { name: "package_name.std", value: "std" }]
    }
    if !session.install(input) { return -171 }
    let request: SessionPackageRequest = SessionPackageRequest { language: "valkyrie", dialect: "", root_package_id: "app" }
    let gate: SessionBuildGate = session.check_for_build(request)
    if gate.input.is_none() || store.checked(input, "app").is_none() { return -172 }
    let verified: ValkyrieVerifiedModules = store.checked(input, "app").unwrap()
    if verified.roots.length() != 1 || verified.instances.length() != 3 || verified.provider_candidates.length() != 4 { return -173 }
    let mut index: usize = 0
    while index < verified.provider_candidates.length() {
        let pair: ValkyrieProviderCandidate = verified.provider_candidates⁅index⁆
        let mut present: bool = false
        let mut m: usize = 0
        while m < verified.mir_modules.length() {
            let mut f: usize = 0
            while f < verified.mir_modules⁅m⁆.functions.length() {
                let method: MirFunction = verified.mir_modules⁅m⁆.functions⁅f⁆
                if method.declaration.index == pair.implementation_id.index && method.entry_block.is_some() { present = true }
                f = f + 1
            }
            m = m + 1
        }
        if !present { return -174 }
        index = index + 1
    }
    return 42
}

micro scoped_provider_probe(requirement: utf8) -> ValkyrieCompileResult {
    let api: ValkyrieSourceUnit = ValkyrieSourceUnit { package_name: "api", path: "api.v", source: r"""namespace api;
trait Marker { micro item(self) -> i64 }
imply i64: Marker { micro item(self) -> i64 { return self } }
[host_contract] micro read<T>(x:T):T where T: Marker
micro f(n:i64)->i64{return read(n)}
""" }
    let adapter: ValkyrieSourceUnit = ValkyrieSourceUnit { package_name: "platform", path: "host.v", source: r"""namespace platform;
trait Marker { micro item(self) -> i64 }
[host_provider(api::read)] private micro native<U>(x:U):U where U: """ ++ requirement ++ r" {return x}" }
    return valkyrie_run_frontend([api, adapter, operator_foundation(), operator_text()])
}

micro provider_binding_probe() -> i64 {
    let reached: i64 = provider_session_probe()
    if reached != 42 { return reached }
    if !scoped_provider_probe("api.Marker").success { return -180 }
    if scoped_provider_probe("Marker").error.code != "valkyrie.typecheck.provider_signature" { return -181 }
    let provider: ValkyrieCompileResult = operator_fixture(r"""namespace sample;
[host_contract] micro read<T>(item:T):T
[host_provider(sample::read)] private micro read_native<U>(item:U):U { return item }
micro f(n:i64)->i64{return read(read(n))}
micro g(n:u32)->u32{return read(n)}
""")
    if !provider.success || provider.provider_candidates.length() != 2 || !invokes_only_contracts(provider, 2, 3) { return -58 }
    let first: ValkyrieProviderCandidate = provider.provider_candidates⁅0⁆
    let second: ValkyrieProviderCandidate = provider.provider_candidates⁅1⁆
    if first.contract_id.index == second.contract_id.index || first.implementation_id.index == second.implementation_id.index { return -59 }
    if provider.instances.length() != 4 { return -108 }
    let mut distinct: bool = false
    let mut index: usize = 0
    let mut matches: usize = 0
    while index < provider.instances.length() {
        let item: ValkyrieSpecializationRecord = provider.instances⁅index⁆
        if item.key.argument_types⁅0⁆.value != provider.instances⁅0⁆.key.argument_types⁅0⁆.value { distinct = true }
        let mut c: usize = 0
        while c < provider.provider_candidates.length() {
            let relation: ValkyrieProviderCandidate = provider.provider_candidates⁅c⁆
            if item.body.index == relation.contract_id.index {
                if !contract_target_present(provider, item.body.index) { return -109 }
                let mut other: usize = 0
                while other < provider.instances.length() {
                    let body: ValkyrieSpecializationRecord = provider.instances⁅other⁆
                    if body.body.index == relation.implementation_id.index {
                        if item.instance.index == body.instance.index || item.key.declaration.index == body.key.declaration.index
                            || item.key.argument_types⁅0⁆.value != body.key.argument_types⁅0⁆.value { return -109 }
                        matches = matches + 1
                    }
                    other = other + 1
                }
            }
            c = c + 1
        }
        index = index + 1
    }
    if matches != 2 || !distinct { return -109 }
    let multiple: ValkyrieCompileResult = operator_fixture(r"""namespace sample;
[host_contract] micro read<T>(x:T):T
[host_provider(sample::read)] private micro a<P>(x:P):P{return x}
[host_provider(sample::read)] private micro b<Q>(x:Q):Q{return x}
micro f(n:i64)->i64{return read(read(n))}
""")
    if !multiple.success || multiple.provider_candidates.length() != 2 || multiple.instances.length() != 3
        || !invokes_only_contracts(multiple, 1, 2) { return -168 }
    if multiple.provider_candidates⁅0⁆.contract_id.index != multiple.provider_candidates⁅1⁆.contract_id.index
        || multiple.provider_candidates⁅0⁆.implementation_id.index == multiple.provider_candidates⁅1⁆.implementation_id.index { return -169 }
    let foreign: ValkyrieCompileResult = operator_fixture(r"""namespace sample;
[host_contract] micro read<T>(x:T):T
[host_provider(sample::read)] [c("sample", "transform")] private micro read_native<U>(x:U):U
micro f(n:i64)->i64{return read(n)}
""")
    if !foreign.success || foreign.provider_candidates.length() != 1 || !invokes_only_contracts(foreign, 1, 1) { return -175 }
    let mut m: usize = 0
    let mut imported: bool = false
    while m < foreign.mir_modules.length() {
        let mut f: usize = 0
        while f < foreign.mir_modules⁅m⁆.functions.length() {
            let method: MirFunction = foreign.mir_modules⁅m⁆.functions⁅f⁆
            if method.declaration.index == foreign.provider_candidates⁅0⁆.implementation_id.index {
                if method.implementation.c_import().is_none() || method.entry_block.is_some() { return -176 }
                imported = method.implementation.c_import().unwrap().library == "sample" && method.implementation.c_import().unwrap().symbol == "transform"
            }
            f = f + 1
        }
        m = m + 1
    }
    if !imported { return -176 }
    let gated: utf8 = r"""namespace sample;
trait Marker { micro item(self) -> i64 }
trait Different { micro item(self) -> i64 }
imply i64: Marker { micro item(self) -> i64 { return self } }
[host_contract] micro read<T>(x:T):T where T: Marker
micro f(n:i64)->i64{return read(n)}
[host_provider(sample::read)] private micro native<U>(x:U):U where U: """
    if !operator_fixture(gated ++ r"Marker {return x}").success { return -177 }
    if operator_fixture(gated ++ r"Different {return x}").error.code != "valkyrie.typecheck.provider_signature" { return -178 }
    if operator_fixture(r"""namespace sample;
trait Marker { micro item(self) -> i64 }
[host_contract] micro read<T>(x:T):T
[host_provider(sample::read)] private micro native<U>(x:U):U where U: Marker { return x }
micro f(n:i64)->i64{return read(n)}
""").error.code != "valkyrie.typecheck.provider_signature" { return -179 }
    if operator_fixture(r"""namespace sample;
trait Marker { micro item(self) -> i64 }
[host_contract] micro read(x:i64):i64
[host_provider(sample::read)] private micro native(x:i64):i64 where U: Marker { return x }
micro f(n:i64)->i64{return read(n)}
""").error.code != "valkyrie.typecheck.provider_signature" { return -182 }
    return 42
}

micro projection_binding_probe() -> i64 {
    # The inner argument of X has no binder of its own in these bodies.
    # A field, a method and an inferred local must carry that same child id.
    let projections: utf8 = r"""namespace sample;
class Box<T>{v:T}
imply Box<T>{
    micro get(self)->T{return self.v}
    infix `++`(self,other:T):T{return other}
}
"""
    let nested_projection: ValkyrieCompileResult = operator_fixture(projections ++ r"""
micro by_field<X>(x:X)->i64 { let inner = x.v; return inner.get() }
micro by_method<X>(x:X)->i64 { let inner = x.get(); inner.v }
micro f(x:Box<Box<i64>>)->i64{return by_field(x)}
micro g(x:Box<Box<i64>>)->i64{return by_method(x)}
""")
    if !nested_projection.success || nested_projection.instances.length() != 4 { return -159 }
    let mut getters: usize = 0
    let mut projections_seen: usize = 0
    let mut m: usize = 0
    while m < nested_projection.mir_modules.length() {
        let functions: [MirFunction] = nested_projection.mir_modules⁅m⁆.functions
        let mut f: usize = 0
        while f < functions.length() {
            let method: MirFunction = functions⁅f⁆
            if method.name == "get" || method.name == "by_field" || method.name == "by_method" {
                let owner: usize = method.params⁅0⁆.ty.value as usize
                let child: u32 = nested_projection.mir_modules⁅m⁆.type_table.records⁅owner⁆.child_ids⁅0⁆
                if method.name == "get" {
                    if method.return_type.value != child { return -160 }
                    getters = getters + 1
                }
                let block: MirBlock = method.blocks⁅0⁆
                let mut i: usize = 0
                while i < block.instructions.length() {
                    let instruction: MirInstruction = block.instructions⁅i⁆
                    match instruction.kind {
                        case FieldGet { object, field }:
                            if method.name == "by_method" {
                                if instruction.ty.value != method.return_type.value { return -161 }
                            } else if instruction.ty.value != child { return -161 }
                            projections_seen = projections_seen + 1
                        else: ()
                    }
                    i = i + 1
                }
            }
            f = f + 1
        }
        m = m + 1
    }
    if getters != 2 || projections_seen != 4 { return -162 }
    let wrong_child: utf8 = r"micro f(x:Box<bool>)->i64{return read(x)}"
    if operator_fixture(projections ++ r"micro read<X>(x:X)->i64{return x.v} " ++ wrong_child).error.code != "valkyrie.typecheck.return_mismatch" { return -163 }
    if operator_fixture(projections ++ r"micro read<X>(x:X)->i64{x.get()} " ++ wrong_child).error.code != "valkyrie.typecheck.return_mismatch" { return -164 }
    let projected_op: ValkyrieCompileResult = operator_fixture(projections ++ r"""
micro combine<X>(x:X)->i64{let y=x ++ 4; return x.`++`(y)}
micro f(x:Box<i64>)->i64{return combine(x)}
""")
    if !projected_op.success || projected_op.stats.specialization_instances != 2 || projected_op.stats.specialization_reused != 1 { return -165 }
    if operator_fixture(projections ++ r"micro read<X>(x:X,y:i64)->i64{return x ++ y} micro f(x:Box<bool>)->i64{return read(x,42)}").error.code != "valkyrie.typecheck.method_call_args" { return -166 }
    return 42
}

[test]
micro `operator forms require visible declarations with matching signatures`() {
    if valkyrie_operator_probe() != 42 { panic("operator binding mismatch") }
}
