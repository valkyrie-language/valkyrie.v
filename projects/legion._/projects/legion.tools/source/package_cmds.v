namespace legion;

using std.io;
using std.collection::{ArrayList};
using std.types::{Result};
using std.data.text.valkyrie;
using std.data.text.von;
using nyar.package_registry;
using nyar.package_manager;
using nyar.language.valkyrie;

structure PackageCommandRequest {
    project: utf8
    package_name: utf8
    version: utf8
    registry: utf8
    token: utf8
    tag: utf8
    access: utf8
    bump: utf8
    query: utf8
    dry_run: bool
    frozen_lockfile: bool
    skip_git_check: bool
    verbose: bool
}

micro empty_package_command_request() -> PackageCommandRequest {
    return PackageCommandRequest {
        project: "",
        package_name: "",
        version: "latest",
        registry: "local",
        token: "",
        tag: "latest",
        access: "public",
        bump: "",
        query: "",
        dry_run: false,
        frozen_lockfile: false,
        skip_git_check: false,
        verbose: false
    }
}

micro parse_package_command_request(args: [utf8]) -> PackageCommandRequest {
    let mut request: PackageCommandRequest = empty_package_command_request()
    let mut i: usize = 0
    while i < args.length() {
        let arg: utf8 = args⁅i⁆
        if arg == "--registry" {
            if i + 1 < args.length() {
                request.registry = args⁅i + 1⁆
            }
            i = i + 2
            continue
        }
        if arg.starts_with("--registry=") {
            request.registry = arg.slice(11, arg.length() - 11)
            i = i + 1
            continue
        }
        if arg == "--version" {
            if i + 1 < args.length() {
                request.version = args⁅i + 1⁆
            }
            i = i + 2
            continue
        }
        if arg.starts_with("--version=") {
            request.version = arg.slice(10, arg.length() - 10)
            i = i + 1
            continue
        }
        if arg == "--token" {
            if i + 1 < args.length() {
                request.token = args⁅i + 1⁆
            }
            i = i + 2
            continue
        }
        if arg == "--tag" {
            if i + 1 < args.length() {
                request.tag = args⁅i + 1⁆
            }
            i = i + 2
            continue
        }
        if arg == "--access" {
            if i + 1 < args.length() {
                request.access = args⁅i + 1⁆
            }
            i = i + 2
            continue
        }
        if arg == "--bump" {
            if i + 1 < args.length() {
                request.bump = args⁅i + 1⁆
            }
            i = i + 2
            continue
        }
        if arg == "--dry-run" {
            request.dry_run = true
            i = i + 1
            continue
        }
        if arg == "--frozen-lockfile" {
            request.frozen_lockfile = true
            i = i + 1
            continue
        }
        if arg == "--skip-git-check" {
            request.skip_git_check = true
            i = i + 1
            continue
        }
        if arg == "-v" || arg == "--verbose" {
            request.verbose = true
            i = i + 1
            continue
        }
        if !arg.starts_with("-") {
            if request.package_name.length() == 0 && (arg.contains("@") || arg.contains(".") || arg.contains("-") || arg.contains("_")) {
                # package name or project path: prefer package when looks like identifier, else project
            }
            if request.project.length() == 0 && (arg.contains("/") || arg.contains("\u005c") || arg == "." || arg == "..") {
                request.project = arg
            } else if request.package_name.length() == 0 {
                request.package_name = arg
                request.query = arg
            } else if request.project.length() == 0 {
                request.project = arg
            }
        }
        i = i + 1
    }
    return request
}

micro open_default_manager(request: PackageCommandRequest) -> Result<PackageManager, utf8> {
    let project_dir: utf8 = match resolve_project_dir(request.project) {
        case Fine(path):
            path
        case Fail(error):
            return Fail(error)
    }
    let cwd: utf8 = match resolve_project_dir("") {
        case Fine(path):
            path
        case Fail(error):
            return Fail(error)
    }
    let registry_root: utf8 = path_join(path_join(cwd, ".valkyrie"), "registry")
    let registry_name: utf8 = request.registry
    let registry: Registry = if registry_name == "npm" {
        default_npm_registry(path_join(registry_root, "npm"))
    } else if registry_name == "mock" {
        new_mock_registry("mock", path_join(registry_root, "mock"))
    } else {
        new_local_registry("local", path_join(registry_root, "local"))
    }
    return Fine(open_package_manager(project_dir, registry))
}

# check 只运行 Nyar 的 Valkyrie 前端（解析、绑定、类型检查、HIR/MIR 校验），
# 不写输出目录、不生成计划快照、不调用 emitter。
micro check_package_name_for_file(file: utf8, package_dirs: [utf8]) -> utf8 {
    let normalized: utf8 = normalize_path(file)
    let mut best_name: utf8 = ""
    let mut best_length: usize = 0
    let mut index: usize = 0
    while index < package_dirs.length() {
        let directory: utf8 = normalize_path(package_dirs⁅index⁆)
        if normalized.starts_with(directory ++ "/") && directory.length() > best_length {
            best_name = legion_last_path_segment(directory)
            best_length = directory.length()
        }
        index = index + 1
    }
    return best_name
}

structure LegionLintOptions {
    enabled: bool
    semantic_enabled: bool
    warn_lines: usize
    error_lines: usize
}

micro empty_lint_options() -> LegionLintOptions {
    return LegionLintOptions {
        enabled: true,
        semantic_enabled: true,
        warn_lines: 1024,
        error_lines: 4096
    }
}

micro parse_lint_limit(text: utf8) -> i64 {
    if text.length() == 0 {
        return -1
    }
    let mut value: i64 = 0
    let mut index: usize = 0
    while index < text.length() {
        let digit_text: utf8 = text.slice(index, 1)
        let mut digit: i64 = -1
        if digit_text == "0" { digit = 0 }
        if digit_text == "1" { digit = 1 }
        if digit_text == "2" { digit = 2 }
        if digit_text == "3" { digit = 3 }
        if digit_text == "4" { digit = 4 }
        if digit_text == "5" { digit = 5 }
        if digit_text == "6" { digit = 6 }
        if digit_text == "7" { digit = 7 }
        if digit_text == "8" { digit = 8 }
        if digit_text == "9" { digit = 9 }
        if digit < 0 {
            return -1
        }
        value = value * 10 + digit
        index = index + 1
    }
    return value
}

micro parse_lint_options(args: [utf8]) -> LegionLintOptions {
    let mut options: LegionLintOptions = empty_lint_options()
    let mut index: usize = 0
    while index < args.length() {
        let arg: utf8 = args⁅index⁆
        if arg == "--no-lint" || arg == "--lint=off" {
            options.enabled = false
        }
        if arg == "--no-semantic-lint" || arg == "--semantic-lint=off" {
            options.semantic_enabled = false
        }
        if arg == "--semantic-lint=on" {
            options.semantic_enabled = true
        }
        if arg.starts_with("--warn-lines=") {
            let parsed: i64 = parse_lint_limit(arg.slice(13, arg.length() - 13))
            if parsed > 0 {
                options.warn_lines = parsed as usize
            }
        }
        if arg.starts_with("--error-lines=") {
            let parsed: i64 = parse_lint_limit(arg.slice(14, arg.length() - 14))
            if parsed > 0 {
                options.error_lines = parsed as usize
            }
        }
        index = index + 1
    }
    return options
}

micro count_source_lines(source: utf8) -> usize {
    if source.length() == 0 {
        return 0
    }
    let parts: [utf8] = source.split("\n")
    let mut count: usize = parts.length()
    if source.ends_with("\n") && count > 0 {
        count = count - 1
    }
    return count
}

# Locale 资源键到稳定机器错误码的关联表；消息键与机器码各自独立演进。
micro diagnostic_code_from_locale_key(key: utf8) -> utf8 {
    if key == "valkyrie.typecheck.initialization_mismatch" { return "VAL_TYPECHECK_INITIALIZATION_MISMATCH" }
    if key == "valkyrie.typecheck.assignment_mismatch" { return "VAL_TYPECHECK_ASSIGNMENT_MISMATCH" }
    if key == "valkyrie.typecheck.compound_assignment_numeric_target" { return "VAL_TYPECHECK_COMPOUND_ASSIGNMENT_NUMERIC_TARGET" }
    if key == "valkyrie.typecheck.compound_assignment_mismatch" { return "VAL_TYPECHECK_COMPOUND_ASSIGNMENT_MISMATCH" }
    if key == "valkyrie.typecheck.invalid_assignment_target" { return "VAL_TYPECHECK_INVALID_ASSIGNMENT_TARGET" }
    if key == "valkyrie.typecheck.assignment_target_not_lvalue" { return "VAL_TYPECHECK_ASSIGNMENT_TARGET_NOT_LVALUE" }
    if key == "valkyrie.typecheck.constant_initialization_mismatch" { return "VAL_TYPECHECK_CONSTANT_INITIALIZATION_MISMATCH" }
    if key == "valkyrie.typecheck.unknown_type" { return "VAL_TYPECHECK_UNKNOWN_TYPE" }
    if key == "valkyrie.typecheck.unknown_cast_type" { return "VAL_TYPECHECK_UNKNOWN_CAST_TYPE" }
    if key == "valkyrie.typecheck.cast" { return "VAL_TYPECHECK_CAST" }
    if key == "valkyrie.typecheck.return_value_in_unit" { return "VAL_TYPECHECK_RETURN_VALUE_IN_UNIT" }
    if key == "valkyrie.typecheck.return_mismatch" { return "VAL_TYPECHECK_RETURN_MISMATCH" }
    if key == "valkyrie.typecheck.return_missing" { return "VAL_TYPECHECK_RETURN_MISSING" }
    if key == "valkyrie.typecheck.if_condition" { return "VAL_TYPECHECK_IF_CONDITION" }
    if key == "valkyrie.typecheck.while_condition" { return "VAL_TYPECHECK_WHILE_CONDITION" }
    if key == "valkyrie.typecheck.undefined_local" { return "VAL_TYPECHECK_UNDEFINED_LOCAL" }
    if key == "valkyrie.typecheck.undefined_identifier" { return "VAL_TYPECHECK_UNDEFINED" }
    if key == "valkyrie.typecheck.immutable_binding" { return "VAL_TYPECHECK_IMMUTABLE" }
    if key == "valkyrie.typecheck.break_outside_loop" { return "VAL_TYPECHECK_BREAK" }
    if key == "valkyrie.typecheck.continue_outside_loop" { return "VAL_TYPECHECK_CONTINUE" }
    if key == "valkyrie.typecheck.unknown_statement" { return "VAL_TYPECHECK_STATEMENT" }
    if key == "valkyrie.typecheck.unknown_expression" { return "VAL_TYPECHECK_EXPR" }
    if key == "valkyrie.typecheck.index_not_integer" { return "VAL_TYPECHECK_INDEX_NOT_INTEGER" }
    if key == "valkyrie.typecheck.index_not_indexable" { return "VAL_TYPECHECK_INDEX_NOT_INDEXABLE" }
    if key == "valkyrie.typecheck.flags_member_missing" { return "VAL_TYPECHECK_FLAGS_MEMBER" }
    if key == "valkyrie.typecheck.enum_variant_missing" { return "VAL_TYPECHECK_ENUM_VARIANT" }
    if key == "valkyrie.typecheck.unary_negate" { return "VAL_TYPECHECK_UNARY_NEGATE" }
    if key == "valkyrie.typecheck.unary_logical_not" { return "VAL_TYPECHECK_UNARY_LOGICAL_NOT" }
    if key == "valkyrie.typecheck.field_missing" { return "VAL_TYPECHECK_FIELD_MISSING" }
    if key == "valkyrie.typecheck.missing_expression" { return "VAL_TYPECHECK_MISSING" }
    if key == "valkyrie.typecheck.flags_match" { return "VAL_TYPECHECK_FLAGS_MATCH" }
    if key == "valkyrie.typecheck.match_empty" { return "VAL_TYPECHECK_MATCH_EMPTY" }
    if key == "valkyrie.typecheck.match_unknown_arm" { return "VAL_TYPECHECK_MATCH_UNKNOWN_ARM" }
    if key == "valkyrie.typecheck.match_else_not_last" { return "VAL_TYPECHECK_MATCH_ELSE_NOT_LAST" }
    if key == "valkyrie.typecheck.match_unknown_pattern" { return "VAL_TYPECHECK_MATCH_UNKNOWN_PATTERN" }
    if key == "valkyrie.typecheck.match_guard" { return "VAL_TYPECHECK_MATCH_GUARD" }
    if key == "valkyrie.typecheck.match_arms_mismatch" { return "VAL_TYPECHECK_MATCH_ARMS" }
    if key == "valkyrie.typecheck.match_non_exhaustive" { return "VAL_TYPECHECK_MATCH_NON_EXHAUSTIVE" }
    if key == "valkyrie.typecheck.pattern_literal_mismatch" { return "VAL_TYPECHECK_PATTERN_LITERAL" }
    if key == "valkyrie.typecheck.pattern_variant_binding" { return "VAL_TYPECHECK_PATTERN_VARIANT_BINDING" }
    if key == "valkyrie.typecheck.pattern_unknown_variant" { return "VAL_TYPECHECK_PATTERN_UNKNOWN_VARIANT" }
    if key == "valkyrie.typecheck.pattern_invalid" { return "VAL_TYPECHECK_PATTERN" }
    if key == "valkyrie.typecheck.if_expression_condition" { return "VAL_TYPECHECK_IF_EXPR_CONDITION" }
    if key == "valkyrie.typecheck.if_expression_missing_else" { return "VAL_TYPECHECK_IF_EXPR_MISSING_ELSE" }
    if key == "valkyrie.typecheck.if_expression_branch_mismatch" { return "VAL_TYPECHECK_IF_EXPR_BRANCH_MISMATCH" }
    if key == "valkyrie.bind.duplicate_function" { return "VAL_BIND_DUPLICATE_FUNCTION" }
    if key == "valkyrie.bind.missing_dependency" { return "VAL_BIND_MISSING_DEPENDENCY" }
    if key == "valkyrie.typecheck.unknown_field_type" { return "VAL_TYPECHECK_UNKNOWN_FIELD_TYPE" }
    if key == "valkyrie.typecheck.unknown_parameter_type" { return "VAL_TYPECHECK_UNKNOWN_PARAM_TYPE" }
    if key == "valkyrie.typecheck.unknown_return_type" { return "VAL_TYPECHECK_UNKNOWN_RETURN_TYPE" }
    if key == "valkyrie.typecheck.duplicate_enum_variant" { return "VAL_TYPECHECK_ENUM_DUPLICATE" }
    if key == "valkyrie.typecheck.constructor_attribute" { return "VAL_TYPECHECK_CONSTRUCTOR_ATTR" }
    if key == "valkyrie.typecheck.duplicate_flags_member" { return "VAL_TYPECHECK_FLAGS_DUPLICATE" }
    if key == "valkyrie.typecheck.flags_value_missing" { return "VAL_TYPECHECK_FLAGS_VALUE_MISSING" }
    if key == "valkyrie.typecheck.flags_value_invalid" { return "VAL_TYPECHECK_FLAGS_VALUE_INVALID" }
    if key == "valkyrie.typecheck.duplicate_flags_bit" { return "VAL_TYPECHECK_FLAGS_DUPLICATE_BIT" }
    if key == "valkyrie.typecheck.missing_parameter_type" { return "VAL_TYPECHECK_MISSING_PARAM_TYPE" }
    if key == "valkyrie.typecheck.missing_return" { return "VAL_TYPECHECK_MISSING_RETURN" }
    if key == "valkyrie.typecheck.unknown_block" { return "VAL_TYPECHECK_BLOCK" }
    if key == "valkyrie.typecheck.binary_logical" { return "VAL_TYPECHECK_BINARY_LOGICAL" }
    if key == "valkyrie.typecheck.binary_flags_equality" { return "VAL_TYPECHECK_BINARY_FLAGS_EQ" }
    if key == "valkyrie.typecheck.binary_comparison_mismatch" { return "VAL_TYPECHECK_BINARY_COMPARE" }
    if key == "valkyrie.typecheck.binary_concat" { return "VAL_TYPECHECK_BINARY_CONCAT" }
    if key == "valkyrie.typecheck.binary_operands_mismatch" { return "VAL_TYPECHECK_BINARY_OPERANDS" }
    if key == "valkyrie.typecheck.ambiguous_custom_operator" { return "VAL_TYPECHECK_AMBIGUOUS_OPERATOR" }
    if key == "valkyrie.typecheck.array_literal_mismatch" { return "VAL_TYPECHECK_ARRAY_LITERAL" }
    if key == "valkyrie.typecheck.variant_field_count" { return "VAL_TYPECHECK_VARIANT_FIELD_COUNT" }
    if key == "valkyrie.typecheck.variant_missing_field" { return "VAL_TYPECHECK_VARIANT_MISSING_FIELD" }
    if key == "valkyrie.typecheck.variant_unknown_field" { return "VAL_TYPECHECK_VARIANT_UNKNOWN_FIELD" }
    if key == "valkyrie.typecheck.variant_field_type" { return "VAL_TYPECHECK_VARIANT_FIELD_TYPE" }
    if key == "valkyrie.typecheck.variant_generic_conflict" { return "VAL_TYPECHECK_VARIANT_GENERIC_CONFLICT" }
    if key == "valkyrie.typecheck.variant_generic_inference" { return "VAL_TYPECHECK_VARIANT_GENERIC_INFER" }
    if key == "valkyrie.typecheck.unknown_structure_type" { return "VAL_TYPECHECK_UNKNOWN_STRUCTURE_TYPE" }
    if key == "valkyrie.typecheck.struct_field_type" { return "VAL_TYPECHECK_STRUCT_FIELD_TYPE" }
    if key == "valkyrie.typecheck.ambiguous_index" { return "VAL_TYPECHECK_AMBIGUOUS_INDEX" }
    if key == "valkyrie.typecheck.ambiguous_index_write" { return "VAL_TYPECHECK_AMBIGUOUS_INDEX_WRITE" }
    if key == "valkyrie.typecheck.flags_member_test_domain" { return "VAL_TYPECHECK_FLAGS_MEMBER_TEST_DOMAIN" }
    if key == "valkyrie.typecheck.flags_combine_domain" { return "VAL_TYPECHECK_FLAGS_COMBINE_DOMAIN" }
    if key == "valkyrie.typecheck.unresolved_method" { return "VAL_TYPECHECK_UNRESOLVED_METHOD" }
    if key == "valkyrie.typecheck.ambiguous_method" { return "VAL_TYPECHECK_AMBIGUOUS_METHOD" }
    if key == "valkyrie.typecheck.method_call_args" { return "VAL_TYPECHECK_METHOD_CALL_ARGS" }
    if key == "valkyrie.typecheck.flags_bits_source" { return "VAL_TYPECHECK_FLAGS_BITS_SOURCE" }
    if key == "valkyrie.typecheck.flags_bits_out_of_range" { return "VAL_TYPECHECK_FLAGS_BITS_OUT_OF_RANGE" }
    if key == "valkyrie.typecheck.ambiguous_associated_call" { return "VAL_TYPECHECK_AMBIGUOUS_ASSOCIATED_CALL" }
    if key == "valkyrie.typecheck.associated_call_args" { return "VAL_TYPECHECK_ASSOCIATED_CALL_ARGS" }
    if key == "valkyrie.typecheck.function_value_call_arity" { return "VAL_TYPECHECK_FUNCTION_VALUE_CALL_ARITY" }
    if key == "valkyrie.typecheck.function_value_call_args" { return "VAL_TYPECHECK_FUNCTION_VALUE_CALL_ARGS" }
    if key == "valkyrie.typecheck.invalid_call_target" { return "VAL_TYPECHECK_CALL_TARGET_INVALID" }
    if key == "valkyrie.typecheck.unresolved_call" { return "VAL_TYPECHECK_UNRESOLVED_CALL" }
    if key == "valkyrie.typecheck.ambiguous_call" { return "VAL_TYPECHECK_AMBIGUOUS_CALL" }
    if key == "valkyrie.typecheck.call_args_mismatch" { return "VAL_TYPECHECK_CALL_ARGS" }
    if key == "valkyrie.typecheck.ambiguous_variant_construction" { return "VAL_TYPECHECK_AMBIGUOUS_VARIANT_CONSTRUCTION" }
    if key == "valkyrie.typecheck.variant_construction_arity" { return "VAL_TYPECHECK_VARIANT_CONSTRUCTION_ARITY" }
    if key == "valkyrie.typecheck.variant_construction_args" { return "VAL_TYPECHECK_VARIANT_CONSTRUCTION_ARGS" }
    if key == "valkyrie.parse.no_sources" { return "VAL_PARSE_NO_SOURCES" }
    if key == "valkyrie.locale.invalid" { return "VAL_LOCALE_INVALID" }
    if key == "valkyrie.locale.key_conflict" { return "VAL_LOCALE_KEY_CONFLICT" }
    if key == "valkyrie.locale.missing_key" { return "VAL_LOCALE_MISSING_KEY" }
    if key == "valkyrie.locale.argument_error" { return "VAL_LOCALE_ARGUMENT_ERROR" }
    if key == "valkyrie.target.retired" { return "VAL_TARGET_RETIRED" }
    if key == "valkyrie.target.unsupported" { return "VAL_TARGET_UNSUPPORTED" }
    if key == "valkyrie.emit.unimplemented" { return "VAL_EMIT_UNIMPLEMENTED" }
    if key == "valkyrie.emit.lowering_failed" { return "VAL_EMIT_LOWERING" }
    if key == "valkyrie.emit.missing_entry" { return "VAL_EMIT_NO_ENTRY" }
    if key == "valkyrie.lex.string_escape" { return "VAL_LEX_STRING_ESCAPE" }
    if key == "valkyrie.lex.string_terminator" { return "VAL_LEX_STRING_TERMINATOR" }
    if key == "valkyrie.lex.triple_character_terminator" { return "VAL_LEX_TRIPLE_CHARACTER_TERMINATOR" }
    if key == "valkyrie.lex.character_escape" { return "VAL_LEX_CHARACTER_ESCAPE" }
    if key == "valkyrie.lex.character_terminator" { return "VAL_LEX_CHARACTER_TERMINATOR" }
    if key == "valkyrie.lex.block_comment" { return "VAL_LEX_BLOCK_COMMENT" }
    if key == "valkyrie.lex.backtick" { return "VAL_LEX_BACKTICK" }
    if key == "valkyrie.lex.raw_string" { return "VAL_LEX_RAW_STRING" }
    if key == "valkyrie.lex.unknown" { return "VAL_LEX_UNKNOWN" }
    if key == "valkyrie.parse.declaration_keyword" { return "VAL_PARSE_DECL_KEYWORD" }
    if key == "valkyrie.parse.attribute_decl_name" { return "VAL_PARSE_ATTRIBUTE_DECL" }
    if key == "valkyrie.parse.unsupported_declaration" { return "VAL_UNSUPPORTED_DECL" }
    if key == "valkyrie.parse.attribute_name" { return "VAL_PARSE_ATTRIBUTE_NAME" }
    if key == "valkyrie.parse.attribute_argument" { return "VAL_PARSE_ATTRIBUTE_ARG" }
    if key == "valkyrie.parse.path_identifier" { return "VAL_PARSE_PATH" }
    if key == "valkyrie.parse.using_binding_identifier" { return "VAL_PARSE_USING_BINDING" }
    if key == "valkyrie.parse.using_alias_identifier" { return "VAL_PARSE_USING_ALIAS" }
    if key == "valkyrie.parse.generic_parameter_identifier" { return "VAL_PARSE_GENERIC_PARAM" }
    if key == "valkyrie.parse.function_name" { return "VAL_PARSE_FUNCTION_NAME" }
    if key == "valkyrie.parse.function_parameter_name" { return "VAL_PARSE_FUNCTION_PARAM" }
    if key == "valkyrie.parse.structure_name" { return "VAL_PARSE_STRUCTURE_NAME" }
    if key == "valkyrie.parse.structure_member" { return "VAL_PARSE_STRUCTURE_MEMBER" }
    if key == "valkyrie.parse.unsupported_operator" { return "VAL_PARSE_OPERATOR" }
    if key == "valkyrie.parse.field_name_required" { return "VAL_PARSE_FIELD_NAME" }
    if key == "valkyrie.parse.struct_literal_field_name" { return "VAL_PARSE_STRUCT_LITERAL_FIELD" }
    if key == "valkyrie.parse.expression_expected" { return "VAL_PARSE_EXPRESSION_EXPECTED" }
    if key == "valkyrie.parse.lambda_parameter_name" { return "VAL_PARSE_LAMBDA_PARAM" }
    if key == "valkyrie.parse.pattern_required" { return "VAL_PARSE_PATTERN_START" }
    if key == "valkyrie.parse.pattern_unconsumed" { return "VAL_PARSE_PATTERN_UNCONSUMED" }
    if key == "valkyrie.parse.match_body_arm" { return "VAL_PARSE_MATCH_BODY" }
    if key == "valkyrie.parse.match_braced_arm" { return "VAL_PARSE_MATCH" }
    if key == "valkyrie.parse.unite_name" { return "VAL_PARSE_UNITE_NAME" }
    if key == "valkyrie.parse.unite_variant_name" { return "VAL_PARSE_UNITE_VARIANT_NAME" }
    if key == "valkyrie.parse.unite_field_name" { return "VAL_PARSE_UNITE_FIELD_NAME" }
    if key == "valkyrie.parse.enum_name" { return "VAL_PARSE_ENUM_NAME" }
    if key == "valkyrie.parse.enum_variant" { return "VAL_PARSE_ENUM_VARIANT" }
    if key == "valkyrie.parse.flags_name" { return "VAL_PARSE_FLAGS_NAME" }
    if key == "valkyrie.parse.flags_member" { return "VAL_PARSE_FLAGS_MEMBER" }
    if key == "valkyrie.parse.constant_name" { return "VAL_PARSE_CONSTANT_NAME" }
    if key == "valkyrie.parse.trait_name" { return "VAL_PARSE_TRAIT_NAME" }
    if key == "valkyrie.parse.trait_body" { return "VAL_PARSE_TRAIT_BODY" }
    if key == "valkyrie.parse.imply_name" { return "VAL_PARSE_IMPLY_NAME" }
    if key == "valkyrie.parse.imply_body" { return "VAL_PARSE_IMPLY_BODY" }
    if key == "valkyrie.parse.type_alias_name" { return "VAL_PARSE_TYPE_ALIAS_NAME" }
    if key == "valkyrie.parse.let_name" { return "VAL_PARSE_LET_NAME" }
    if key == "valkyrie.parse.loop_name" { return "VAL_PARSE_LOOP_NAME" }
    if key == "valkyrie.parse.function_param_open" { return "VAL_PARSE_FUNCTION_PARAM_OPEN" }
    if key == "valkyrie.parse.function_param_close" { return "VAL_PARSE_FUNCTION_PARAM_CLOSE" }
    if key == "valkyrie.parse.function_body_open" { return "VAL_PARSE_FUNCTION_BODY_OPEN" }
    if key == "valkyrie.parse.positional_struct_close" { return "VAL_PARSE_POSITIONAL_STRUCT_CLOSE" }
    if key == "valkyrie.parse.extra_closing_brace" { return "VAL_PARSE_EXTRA_CLOSING_BRACE" }
    if key == "valkyrie.parse.attribute_missing_declaration" { return "VAL_PARSE_ATTRIBUTE_MISSING_DECL" }
    if key == "valkyrie.parse.namespace_close" { return "VAL_PARSE_NAMESPACE_CLOSE" }
    if key == "valkyrie.parse.attribute_arg_separator" { return "VAL_PARSE_ATTRIBUTE_ARG_SEPARATOR" }
    if key == "valkyrie.parse.attribute_close_paren" { return "VAL_PARSE_ATTRIBUTE_CLOSE_PAREN" }
    if key == "valkyrie.parse.attribute_close_bracket" { return "VAL_PARSE_ATTRIBUTE_CLOSE_BRACKET" }
    if key == "valkyrie.parse.using_separator_brace" { return "VAL_PARSE_USING_SEPARATOR_BRACE" }
    if key == "valkyrie.parse.using_empty" { return "VAL_PARSE_USING_EMPTY" }
    if key == "valkyrie.parse.using_separator_paren" { return "VAL_PARSE_USING_SEPARATOR_PAREN" }
    if key == "valkyrie.parse.generic_separator" { return "VAL_PARSE_GENERIC_SEPARATOR" }
    if key == "valkyrie.parse.function_default_expr" { return "VAL_PARSE_FUNCTION_DEFAULT_EXPR" }
    if key == "valkyrie.parse.function_param_separator" { return "VAL_PARSE_FUNCTION_PARAM_SEPARATOR" }
    if key == "valkyrie.parse.function_return_type" { return "VAL_PARSE_FUNCTION_RETURN_TYPE" }
    if key == "valkyrie.parse.structure_positional_type" { return "VAL_PARSE_STRUCTURE_POSITIONAL_TYPE" }
    if key == "valkyrie.parse.structure_close" { return "VAL_PARSE_STRUCTURE_CLOSE" }
    if key == "valkyrie.parse.structure_body" { return "VAL_PARSE_STRUCTURE_BODY" }
    if key == "valkyrie.parse.unite_open" { return "VAL_PARSE_UNITE_OPEN" }
    if key == "valkyrie.parse.unite_field_close" { return "VAL_PARSE_UNITE_FIELD_CLOSE" }
    if key == "valkyrie.parse.unite_variant_close" { return "VAL_PARSE_UNITE_VARIANT_CLOSE" }
    if key == "valkyrie.parse.enum_open" { return "VAL_PARSE_ENUM_OPEN" }
    if key == "valkyrie.parse.flags_open" { return "VAL_PARSE_FLAGS_OPEN" }
    if key == "valkyrie.parse.trait_open" { return "VAL_PARSE_TRAIT_OPEN" }
    if key == "valkyrie.parse.imply_open" { return "VAL_PARSE_IMPLY_OPEN" }
    if key == "valkyrie.parse.block_open" { return "VAL_PARSE_BLOCK_OPEN" }
    if key == "valkyrie.parse.unite_empty" { return "VAL_PARSE_UNITE_EMPTY" }
    if key == "valkyrie.parse.enum_empty" { return "VAL_PARSE_ENUM_EMPTY" }
    if key == "valkyrie.parse.flags_empty" { return "VAL_PARSE_FLAGS_EMPTY" }
    if key == "valkyrie.parse.constant_value" { return "VAL_PARSE_CONSTANT_VALUE" }
    if key == "valkyrie.parse.type_alias_equals" { return "VAL_PARSE_TYPE_ALIAS_EQUALS" }
    if key == "valkyrie.parse.type_alias_target" { return "VAL_PARSE_TYPE_ALIAS_TARGET" }
    if key == "valkyrie.parse.block_close" { return "VAL_PARSE_BLOCK_CLOSE" }
    if key == "valkyrie.parse.let_type" { return "VAL_PARSE_LET_TYPE" }
    if key == "valkyrie.parse.let_value" { return "VAL_PARSE_LET_VALUE" }
    if key == "valkyrie.parse.loop_in" { return "VAL_PARSE_LOOP_IN" }
    if key == "valkyrie.parse.call_close_paren" { return "VAL_PARSE_CALL_CLOSE_PAREN" }
    if key == "valkyrie.parse.index_close" { return "VAL_PARSE_INDEX_CLOSE" }
    if key == "valkyrie.parse.cast_target" { return "VAL_PARSE_CAST_TARGET" }
    if key == "valkyrie.parse.struct_literal_colon" { return "VAL_PARSE_STRUCT_LITERAL_COLON" }
    if key == "valkyrie.parse.struct_literal_close" { return "VAL_PARSE_STRUCT_LITERAL_CLOSE" }
    if key == "valkyrie.parse.tuple_close" { return "VAL_PARSE_TUPLE_CLOSE" }
    if key == "valkyrie.parse.paren_close" { return "VAL_PARSE_PAREN_CLOSE" }
    if key == "valkyrie.parse.array_close" { return "VAL_PARSE_ARRAY_CLOSE" }
    if key == "valkyrie.parse.locale_key" { return "VAL_PARSE_LOCALE_KEY" }
    if key == "valkyrie.parse.locale_key_segment" { return "VAL_PARSE_LOCALE_KEY_SEGMENT" }
    if key == "valkyrie.parse.locale_close_paren" { return "VAL_PARSE_LOCALE_CLOSE_PAREN" }
    if key == "valkyrie.parse.lambda_param_open" { return "VAL_PARSE_LAMBDA_PARAM_OPEN" }
    if key == "valkyrie.parse.lambda_param_separator" { return "VAL_PARSE_LAMBDA_PARAM_SEPARATOR" }
    if key == "valkyrie.parse.lambda_param_close" { return "VAL_PARSE_LAMBDA_PARAM_CLOSE" }
    if key == "valkyrie.parse.lambda_return_type" { return "VAL_PARSE_LAMBDA_RETURN_TYPE" }
    if key == "valkyrie.parse.lambda_body_open" { return "VAL_PARSE_LAMBDA_BODY_OPEN" }
    if key == "valkyrie.parse.match_open" { return "VAL_PARSE_MATCH_OPEN" }
    if key == "valkyrie.parse.match_else_colon" { return "VAL_PARSE_MATCH_ELSE_COLON" }
    if key == "valkyrie.parse.match_case_colon" { return "VAL_PARSE_MATCH_CASE_COLON" }
    if key == "valkyrie.parse.match_close" { return "VAL_PARSE_MATCH_CLOSE" }
    if key == "valkyrie.mir.unknown_expression" { return "VAL_MIR_UNKNOWN_EXPR" }
    if key == "valkyrie.mir.missing_expression" { return "VAL_MIR_MISSING_EXPR" }
    if key == "valkyrie.mir.unknown_match_arm" { return "VAL_MIR_UNKNOWN_MATCH_ARM" }
    if key == "valkyrie.mir.missing_return" { return "VAL_MIR_MISSING_RETURN" }
    if key == "valkyrie.mir.unknown_block" { return "VAL_MIR_UNKNOWN_BLOCK" }
    if key == "valkyrie.mir.unknown_statement" { return "VAL_MIR_UNKNOWN_STATEMENT" }
    if key == "valkyrie.mir.compound_field_assign" { return "VAL_MIR_COMPOUND_FIELD_ASSIGN" }
    if key == "valkyrie.mir.compound_index_assign" { return "VAL_MIR_COMPOUND_INDEX_ASSIGN" }
    if key == "valkyrie.mir.invalid_assign_target" { return "VAL_MIR_INVALID_ASSIGN_TARGET" }
    if key == "valkyrie.mir.break_outside_loop" { return "VAL_MIR_BREAK_OUTSIDE_LOOP" }
    if key == "valkyrie.mir.continue_outside_loop" { return "VAL_MIR_CONTINUE_OUTSIDE_LOOP" }
    if key == "valkyrie.mir.result_out_of_range" { return "VAL_MIR_RESULT_OUT_OF_RANGE" }
    if key == "valkyrie.mir.unary_operand_out_of_range" { return "VAL_MIR_UNARY_OPERAND_OUT_OF_RANGE" }
    if key == "valkyrie.mir.binary_operand_out_of_range" { return "VAL_MIR_BINARY_OPERAND_OUT_OF_RANGE" }
    if key == "valkyrie.mir.call_missing_symbol" { return "VAL_MIR_CALL_MISSING_SYMBOL" }
    if key == "valkyrie.mir.call_argument_out_of_range" { return "VAL_MIR_CALL_ARGUMENT_OUT_OF_RANGE" }
    if key == "valkyrie.mir.field_get_out_of_range" { return "VAL_MIR_FIELD_GET_OUT_OF_RANGE" }
    if key == "valkyrie.mir.field_set_out_of_range" { return "VAL_MIR_FIELD_SET_OUT_OF_RANGE" }
    if key == "valkyrie.mir.index_get_out_of_range" { return "VAL_MIR_INDEX_GET_OUT_OF_RANGE" }
    if key == "valkyrie.mir.index_set_out_of_range" { return "VAL_MIR_INDEX_SET_OUT_OF_RANGE" }
    if key == "valkyrie.mir.struct_new_out_of_range" { return "VAL_MIR_STRUCT_NEW_OUT_OF_RANGE" }
    if key == "valkyrie.mir.array_literal_out_of_range" { return "VAL_MIR_ARRAY_LITERAL_OUT_OF_RANGE" }
    if key == "valkyrie.mir.tuple_literal_out_of_range" { return "VAL_MIR_TUPLE_LITERAL_OUT_OF_RANGE" }
    if key == "valkyrie.mir.variant_construct_out_of_range" { return "VAL_MIR_VARIANT_CONSTRUCT_OUT_OF_RANGE" }
    if key == "valkyrie.mir.variant_test_out_of_range" { return "VAL_MIR_VARIANT_TEST_OUT_OF_RANGE" }
    if key == "valkyrie.mir.variant_field_out_of_range" { return "VAL_MIR_VARIANT_FIELD_OUT_OF_RANGE" }
    if key == "valkyrie.mir.cast_out_of_range" { return "VAL_MIR_CAST_OUT_OF_RANGE" }
    if key == "valkyrie.mir.store_local_out_of_range" { return "VAL_MIR_STORE_LOCAL_OUT_OF_RANGE" }
    if key == "valkyrie.mir.return_out_of_range" { return "VAL_MIR_RETURN_OUT_OF_RANGE" }
    if key == "valkyrie.mir.condition_out_of_range" { return "VAL_MIR_CONDITION_OUT_OF_RANGE" }
    if key == "valkyrie.mir.missing_entry_block" { return "VAL_MIR_MISSING_ENTRY_BLOCK" }
    if key == "valkyrie.mir.jump_target_missing" { return "VAL_MIR_JUMP_TARGET_MISSING" }
    if key == "valkyrie.mir.cond_branch_target_missing" { return "VAL_MIR_COND_BRANCH_TARGET_MISSING" }
    if key == "valkyrie.lint.prefer_match" { return "valkyrie.prefer-match" }
    if key == "valkyrie.lint.raw_flags" { return "valkyrie.raw-flags" }
    if key == "valkyrie.lint.raw_discriminant" { return "valkyrie.raw-discriminant" }
    if key == "legion.lint.file_lines_error" { return "legion.lint.file_lines_error" }
    if key == "legion.lint.file_lines_warning" { return "legion.lint.file_lines_warning" }
    if key == "legion.check.read_file_failed" { return "legion.check.read_file_failed" }
    if key == "legion.check.failed" { return "legion.check.failed" }
    if key == "legion.check.passed" { return "legion.check.passed" }
    if key == "legion.check.plan_failed" { return "legion.check.plan_failed" }
    if key == "legion.check.context_failed" { return "legion.check.context_failed" }
    if key == "legion.check.parse_project_manifest_failed" { return "legion.check.parse_project_manifest_failed" }
    if key == "legion.check.missing_workspace_manifest" { return "legion.check.missing_workspace_manifest" }
    if key == "legion.check.empty_workspace_members" { return "legion.check.empty_workspace_members" }
    if key == "legion.check.parse_workspace_manifest_failed" { return "legion.check.parse_workspace_manifest_failed" }
    if key == "legion.check.missing_manifest" { return "legion.check.missing_manifest" }
    if key == "legion.check.completed" { return "legion.check.completed" }
    if key == "legion.pkg.install_failed" { return "legion.pkg.install_failed" }
    if key == "legion.pkg.installed" { return "legion.pkg.installed" }
    if key == "legion.pkg.dependencies_install_failed" { return "legion.pkg.dependencies_install_failed" }
    if key == "legion.pkg.no_dependencies" { return "legion.pkg.no_dependencies" }
    if key == "legion.pkg.dependencies_installed" { return "legion.pkg.dependencies_installed" }
    if key == "legion.pkg.remove_requires_name" { return "legion.pkg.remove_requires_name" }
    if key == "legion.pkg.removed" { return "legion.pkg.removed" }
    if key == "legion.pkg.update_requires_name" { return "legion.pkg.update_requires_name" }
    if key == "legion.pkg.update_failed" { return "legion.pkg.update_failed" }
    if key == "legion.pkg.updated" { return "legion.pkg.updated" }
    if key == "legion.pkg.no_match" { return "legion.pkg.no_match" }
    if key == "legion.pkg.info_requires_name" { return "legion.pkg.info_requires_name" }
    if key == "legion.pkg.query_failed" { return "legion.pkg.query_failed" }
    if key == "legion.vendor.usage" { return "legion.vendor.usage" }
    if key == "legion.vendor.logged_in" { return "legion.vendor.logged_in" }
    if key == "legion.vendor.login_failed" { return "legion.vendor.login_failed" }
    if key == "legion.vendor.unknown_subcommand" { return "legion.vendor.unknown_subcommand" }
    return ""
}

micro diagnostic_entries_from_locale_text(source: utf8, language: utf8) -> [DiagnosticMessageEntry] {
    match parse_von(source) {
        case Fine(value):
            let fields: [VonField] = von_as_object(value)
            let mut collected: ArrayList<DiagnosticMessageEntry> = ArrayList::new(fields.length())
            let mut index: usize = 0
            while index < fields.length() {
                let field: VonField = fields⁅index⁆
                let code: utf8 = diagnostic_code_from_locale_key(field.name)
                if code.length() > 0 {
                    collected.push(DiagnosticMessageEntry {
                        owner: "nyar.language.valkyrie",
                        code: code,
                        language: language,
                        template: von_as_text(field.value)
                    })
                }
                index = index + 1
            }
            return collected.to_array()
        case Fail(_):
            return []
    }
}

micro valkyrie_locale_package_dir(package_dirs: [utf8]) -> utf8 {
    let mut index: usize = 0
    while index < package_dirs.length() {
        let directory: utf8 = normalize_path(package_dirs⁅index⁆)
        if legion_last_path_segment(directory) == "nyar.language" {
            return directory
        }
        index = index + 1
    }
    return ""
}

# 从语言包的 locale/<language>.von 加载整句诊断模板；缺失或解析失败时回退到编译器内置表。
micro valkyrie_diagnostic_entries_for_language(package_dirs: [utf8], language: utf8) -> [DiagnosticMessageEntry] {
    let package_dir: utf8 = valkyrie_locale_package_dir(package_dirs)
    if package_dir.length() > 0 {
        let locale_path: utf8 = path_join(path_join(package_dir, "locale"), language ++ ".von")
        match std.io.read_file_text(locale_path) {
            case Fine(source):
                let entries: [DiagnosticMessageEntry] = diagnostic_entries_from_locale_text(source, language)
                if entries.length() > 0 {
                    return entries
                }
            case Fail(_):
                ()
        }
    }
    let mut fallback: ArrayList<DiagnosticMessageEntry> = ArrayList::new(0)
    let builtin: [DiagnosticMessageEntry] = valkyrie_builtin_diagnostic_entries()
    let mut index: usize = 0
    while index < builtin.length() {
        if builtin⁅index⁆.language == language {
            fallback.push(builtin⁅index⁆)
        }
        index = index + 1
    }
    return fallback.to_array()
}

micro legion_localized_message(entries: [DiagnosticMessageEntry], code: utf8, arguments: [DiagnosticArgument], language: utf8) -> utf8 {
    let template: utf8 = find_diagnostic_template(entries, "nyar.language.valkyrie", code, language)
    if template.length() > 0 {
        return apply_diagnostic_template(template, arguments)
    }
    return ""
}

micro legion_builtin_message(code: utf8, arguments: [DiagnosticArgument], language: utf8) -> utf8 {
    return legion_localized_message(valkyrie_builtin_diagnostic_entries(), code, arguments, language)
}

micro check_plan_sources(plan: LegionCompilePlan, lint: LegionLintOptions) -> bool {
    let files: [utf8] = plan.source_closure.files
    let package_dirs: [utf8] = plan.source_closure.package_dirs
    let entries: [DiagnosticMessageEntry] = valkyrie_diagnostic_entries_for_language(package_dirs, "zh-CN")
    let mut units: ArrayList<ValkyrieSourceUnit> = ArrayList::new(files.length())
    let mut lint_failed: bool = false
    let mut index: usize = 0
    while index < files.length() {
        let file: utf8 = files⁅index⁆
        match std.io.read_file_text(file) {
            case Fine(source):
                if lint.enabled {
                    let line_count: usize = count_source_lines(source)
                    if line_count > lint.error_lines {
                        let message: utf8 = legion_localized_message(entries, "legion.lint.file_lines_error", [
                            DiagnosticArgument { name: "threshold", value: "{lint.error_lines}" }
                        ], "zh-CN")
                        std.io.error(file ++ ":" ++ "{line_count}" ++ ": " ++ message ++ " [VAL_LINT_FILE_LINES]")
                        lint_failed = true
                    }
                    else if line_count > lint.warn_lines {
                        let message: utf8 = legion_localized_message(entries, "legion.lint.file_lines_warning", [
                            DiagnosticArgument { name: "threshold", value: "{lint.warn_lines}" }
                        ], "zh-CN")
                        std.io.print_line(file ++ ":" ++ "{line_count}" ++ ": " ++ message ++ " [VAL_LINT_FILE_LINES]")
                    }
                }
                units.push(ValkyrieSourceUnit {
                    package_name: check_package_name_for_file(file, package_dirs),
                    path: file,
                    source: source
                })
            case Fail(error):
                let message: utf8 = legion_localized_message(entries, "legion.check.read_file_failed", [
                    DiagnosticArgument { name: "file", value: file }
                ], "zh-CN")
                std.io.error(message)
                return false
        }
        index = index + 1
    }
    let result: ValkyrieCompileResult = valkyrie_run_frontend(units.to_array())
    if !result.success {
        std.io.error(format_compile_error_localized(result.error, entries, "zh-CN"))
        return false
    }
    if lint.enabled && lint.semantic_enabled {
        let findings: [ValkyrieLintFinding] = valkyrie_lint_units(units.to_array(), result.parsed_modules)
        let mut finding_index: usize = 0
        while finding_index < findings.length() {
            let finding: ValkyrieLintFinding = findings⁅finding_index⁆
            let template: utf8 = find_diagnostic_template(entries, "nyar.language.valkyrie", finding.rule, "zh-CN")
            let message: utf8 = if template.length() > 0 {
                apply_diagnostic_template(template, finding.arguments)
            }
            else {
                finding.message
            }
            std.io.print_line(finding.path ++ ":" ++ "{finding.line}" ++ ":" ++ "{finding.column}"
                ++ ": " ++ finding.severity ++ ": " ++ message ++ " [" ++ finding.rule ++ "]")
            finding_index = finding_index + 1
        }
    }
    if lint_failed {
        std.io.error(legion_localized_message(entries, "legion.check.failed", [], "zh-CN"))
        return false
    }
    let passed: utf8 = legion_localized_message(entries, "legion.check.passed", [
        DiagnosticArgument { name: "project", value: plan.project_name },
        DiagnosticArgument { name: "count", value: "{files.length()}" }
    ], "zh-CN")
    std.io.print_line(passed)
    return true
}

micro check_single_project(project_dir: utf8, requested_target: utf8, verbose: bool, lint: LegionLintOptions) -> bool {
    let manifest_path: utf8 = path_join(project_dir, "legion.von")
    let auto_link: WorkspaceAutoLinkResult = try_load_workspace_auto_link(project_dir)
    match legion_read_project_manifest(manifest_path, auto_link.core, auto_link.std, auto_link.has_default) {
        case Fine(manifest):
            let request: BuildRequest = BuildRequest {
                project: project_dir,
                target: requested_target,
                output: "",
                verbose: verbose
            }
            match legion_build_contexts(project_dir, manifest_path, manifest, request) {
                case Fine(contexts):
                    let mut ok: bool = true
                    let mut context_index: usize = 0
                    while context_index < contexts.length() {
                        match build_compile_plan(contexts⁅context_index⁆, manifest) {
                            case Fine(plan):
                                if !check_plan_sources(plan, lint) {
                                    ok = false
                                }
                            case Fail(error):
                                std.io.error(legion_builtin_message("legion.check.plan_failed", [
                                    DiagnosticArgument { name: "detail", value: error.message }
                                ], "zh-CN"))
                                ok = false
                        }
                        context_index = context_index + 1
                    }
                    return ok
                case Fail(error):
                    std.io.error(legion_builtin_message("legion.check.context_failed", [
                        DiagnosticArgument { name: "detail", value: error.message }
                    ], "zh-CN"))
                    return false
            }
        case Fail(error):
            std.io.error(legion_builtin_message("legion.check.parse_project_manifest_failed", [
                DiagnosticArgument { name: "detail", value: error.message }
            ], "zh-CN"))
            return false
    }
}

micro check_workspace(project_dir: utf8, requested_target: utf8, verbose: bool, lint: LegionLintOptions) -> bool {
    let manifest_path: utf8 = find_workspace_manifest_path(project_dir)
    if manifest_path.length() == 0 {
        std.io.error(legion_builtin_message("legion.check.missing_workspace_manifest", [], "zh-CN"))
        return false
    }
    let workspace_dir: utf8 = workspace_root_dir(manifest_path)
    match legion_read_workspace_manifest(manifest_path) {
        case Fine(manifest):
            let members: [utf8] = manifest.members
            if members.length() == 0 {
                std.io.error(legion_builtin_message("legion.check.empty_workspace_members", [], "zh-CN"))
                return false
            }
            let mut ok: bool = true
            let mut member_index: usize = 0
            while member_index < members.length() {
                let member_dir: utf8 = path_join(workspace_dir, members⁅member_index⁆)
                if std.io.file_exists(path_join(member_dir, "legions.von")) {
                    if !check_workspace(member_dir, requested_target, verbose, lint) {
                        ok = false
                    }
                }
                else if std.io.file_exists(path_join(member_dir, "legion.von")) {
                    if !check_single_project(member_dir, requested_target, verbose, lint) {
                        ok = false
                    }
                }
                member_index = member_index + 1
            }
            return ok
        case Fail(error):
            std.io.error(legion_builtin_message("legion.check.parse_workspace_manifest_failed", [
                DiagnosticArgument { name: "detail", value: error.message }
            ], "zh-CN"))
            return false
    }
}

micro execute_check_from_request(request: BuildRequest, lint: LegionLintOptions) -> unit {
    let project_dir: utf8 = match resolve_project_dir(request.project) {
        case Fine(path):
            path
        case Fail(error):
            std.io.error(error)
            return
    }
    let project_manifest: utf8 = path_join(project_dir, "legion.von")
    let workspace_manifest: utf8 = find_workspace_manifest_path(project_dir)
    let mut ok: bool = false
    if std.io.file_exists(project_manifest) {
        ok = check_single_project(project_dir, request.target, request.verbose, lint)
    }
    else if workspace_manifest.length() > 0 {
        ok = check_workspace(project_dir, request.target, request.verbose, lint)
    }
    else {
        std.io.error(legion_builtin_message("legion.check.missing_manifest", [], "zh-CN"))
        return
    }
    if ok {
        std.io.print_line(legion_builtin_message("legion.check.completed", [], "zh-CN"))
    }
}

micro execute_registry_publish() -> unit {
    std.io.error("Registry publishing requires a verified distribution provider")
}

micro execute_install(args: [utf8]) -> unit {
    let request: PackageCommandRequest = parse_package_command_request(args)
    let mut manager: PackageManager = match open_default_manager(request) {
        case Fine(value):
            value
        case Fail(error):
            std.io.error(error)
            return
    }
    manager.frozen_lockfile = request.frozen_lockfile
    if request.package_name.length() > 0 {
        let install_attempt: PackageInstallAttempt = manager_install_one_attempt(manager, request.package_name, request.version)
        if !install_attempt.ok {
            std.io.error(legion_builtin_message("legion.pkg.install_failed", [
                DiagnosticArgument { name: "detail", value: install_attempt.error }
            ], "zh-CN"))
        } else {
            let package: Package = install_attempt.package
            std.io.print_line(legion_builtin_message("legion.pkg.installed", [
                DiagnosticArgument { name: "name", value: package.name },
                DiagnosticArgument { name: "version", value: package.version }
            ], "zh-CN"))
        }
        return
    }
    let deps_attempt: CountInstallAttempt = manager_install_dependencies_attempt(manager)
    if !deps_attempt.ok {
        std.io.error(legion_builtin_message("legion.pkg.dependencies_install_failed", [
            DiagnosticArgument { name: "detail", value: deps_attempt.error }
        ], "zh-CN"))
        return
    }
    let count: usize = deps_attempt.count
    if count == 0 {
        std.io.print_line(legion_builtin_message("legion.pkg.no_dependencies", [], "zh-CN"))
    } else {
        std.io.print_line(legion_builtin_message("legion.pkg.dependencies_installed", [], "zh-CN"))
    }
}

micro execute_add(args: [utf8]) -> unit {
    execute_install(args)
}

micro execute_remove(args: [utf8]) -> unit {
    let request: PackageCommandRequest = parse_package_command_request(args)
    if request.package_name.length() == 0 {
        std.io.error(legion_builtin_message("legion.pkg.remove_requires_name", [], "zh-CN"))
        return
    }
    let mut manager: PackageManager = match open_default_manager(request) {
        case Fine(value):
            value
        case Fail(error):
            std.io.error(error)
            return
    }
    lock_remove_package(manager.lock_file, request.package_name)
    save_lock_file(manager.lock_file)
    std.io.print_line(legion_builtin_message("legion.pkg.removed", [
        DiagnosticArgument { name: "name", value: request.package_name }
    ], "zh-CN"))
}

micro execute_update(args: [utf8]) -> unit {
    let request: PackageCommandRequest = parse_package_command_request(args)
    let mut manager: PackageManager = match open_default_manager(request) {
        case Fine(value):
            value
        case Fail(error):
            std.io.error(error)
            return
    }
    let package_name: utf8 = request.package_name
    if package_name.length() == 0 {
        std.io.error(legion_builtin_message("legion.pkg.update_requires_name", [], "zh-CN"))
        return
    }
    lock_remove_package(manager.lock_file, package_name)
    let update_attempt: PackageInstallAttempt = manager_install_one_attempt(manager, package_name, request.version)
    if !update_attempt.ok {
        std.io.error(legion_builtin_message("legion.pkg.update_failed", [
            DiagnosticArgument { name: "detail", value: update_attempt.error }
        ], "zh-CN"))
        return
    }
    let package: Package = update_attempt.package
    std.io.print_line(legion_builtin_message("legion.pkg.updated", [
        DiagnosticArgument { name: "name", value: package.name },
        DiagnosticArgument { name: "version", value: package.version }
    ], "zh-CN"))
}

micro execute_search(args: [utf8]) -> unit {
    let request: PackageCommandRequest = parse_package_command_request(args)
    let manager: PackageManager = match open_default_manager(request) {
        case Fine(value):
            value
        case Fail(error):
            std.io.error(error)
            return
    }
    let results: RegistryResult<[Package]> = manager_search(manager, request.query)
    match results {
        case Fine(packages):
            print_search_results(packages)
        case Fail(error):
            std.io.error("Registry search failed: " ++ error)
    }
}

private micro print_search_results(packages: [Package]) -> unit {
    if packages.length() == 0 {
        std.io.print_line(legion_builtin_message("legion.pkg.no_match", [], "zh-CN"))
        return
    }
    let mut i: usize = 0
    while i < packages.length() {
        let package: Package = packages⁅i⁆
        std.io.print_line(package.name ++ "@" ++ package.version ++ "  " ++ package.description)
        i = i + 1
    }
}

micro execute_info(args: [utf8]) -> unit {
    let request: PackageCommandRequest = parse_package_command_request(args)
    if request.package_name.length() == 0 {
        std.io.error(legion_builtin_message("legion.pkg.info_requires_name", [], "zh-CN"))
        return
    }
    let manager: PackageManager = match open_default_manager(request) {
        case Fine(value):
            value
        case Fail(error):
            std.io.error(error)
            return
    }
    let info_attempt: RegistryPackageAttempt = manager_info_attempt(manager, request.package_name)
    if !info_attempt.ok {
        std.io.error(legion_builtin_message("legion.pkg.query_failed", [
            DiagnosticArgument { name: "detail", value: info_attempt.error }
        ], "zh-CN"))
        return
    }
    let package: Package = info_attempt.package
    std.io.print_line("name:        " ++ package.name)
    std.io.print_line("version:     " ++ package.version)
    std.io.print_line("description: " ++ package.description)
}

micro execute_vendor(args: [utf8]) -> unit {
    if args.length() == 0 {
        std.io.error(legion_builtin_message("legion.vendor.usage", [], "zh-CN"))
        return
    }
    let sub: utf8 = args⁅0⁆
    let rest: [utf8] = collect_tail_args(args, 1)
    let request: PackageCommandRequest = parse_package_command_request(rest)
    let manager: PackageManager = match open_default_manager(request) {
        case Fine(value):
            value
        case Fail(error):
            std.io.error(error)
            return
    }
    if sub == "login" {
        let result: TokenVerifyResult = manager_vendor_login(manager, request.token)
        if result.valid {
            std.io.print_line(legion_builtin_message("legion.vendor.logged_in", [
                DiagnosticArgument { name: "registry", value: request.registry },
                DiagnosticArgument { name: "username", value: result.username }
            ], "zh-CN"))
        } else {
            std.io.error(legion_builtin_message("legion.vendor.login_failed", [
                DiagnosticArgument { name: "detail", value: result.error_message }
            ], "zh-CN"))
        }
        return
    }
    if sub == "whoami" {
        let result: TokenVerifyResult = manager_vendor_login(manager, "local-token")
        if result.valid {
            std.io.print_line(result.username)
        } else {
            std.io.error(result.error_message)
        }
        return
    }
    if sub == "list" || sub == "logout" {
        std.io.print_line("vendor " ++ sub ++ "：本地注册表无需持久化凭证")
        return
    }
    std.io.error(legion_builtin_message("legion.vendor.unknown_subcommand", [
        DiagnosticArgument { name: "subcommand", value: sub }
    ], "zh-CN"))
}
