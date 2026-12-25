// template.node — Node-API 绑定面类型声明骨架。
//
// 状态：blocked（未构建、未装载、未打包）。本文件仅为元数据骨架，不代表 N-API
// 绑定已接通；禁止据此把加载 .node 或固定返回值当作通过。
// hostAbi: node-api；contractNamespace 由核心 template::template_contract_namespace()
// 提供，本文件不内嵌字面量。
// 导出 ABI 仅对应 bool / utf8 / i64 / i64[] / unit。

/** 错误来源 owner。 */
export type NodeErrorOrigin = "Core" | "Host" | "Adapter" | "Binding";

/** 边界错误形态：扁平标量；core_code 仅在 has_core_code = true 时有效；resource 进 identity，operation 进 operation；缺席字段保持零值 / false。 */
export interface NodeError {
  core_code: number;
  has_core_code: boolean;
  cause: number;
  identity: number;
  has_identity: boolean;
  operation: number;
  has_operation: boolean;
  span_start: number;
  span_end: number;
  has_span: boolean;
  origin: NodeErrorOrigin;
}

/** 边界诊断形态：code / message / 严重度 / span 来自核心 Diagnostic；resource 来自 TemplateDiagnosticRecord。 */
export interface NodeTemplateDiagnostic {
  resource: number;
  has_resource: boolean;
  code: string;
  message: string;
  severity: number;
  span_start: number;
  span_end: number;
  has_span: boolean;
}

/**
 * 绑定面局部故障码投影。
 * 3001 AlreadyReleased / 3002 InvalidHandle / 3003 Cancelled /
 * 3004 ExportMissing / 3005 CapabilityMissing / 3006 DiagnosticFault /
 * 3011 命名空间为空 / 3012 修订号非正 / 3013 序列化版本号非正。
 */
export type BindingFaultCode = 3001 | 3002 | 3003 | 3004 | 3005 | 3006 | 3011 | 3012 | 3013 | number;

/**
 * 合同命名空间查询：接通核心 template::template_contract_namespace()；运行时未构建。
 * 配对协议：返回值仅在 contract_status() === 0 时有效；状态非 0 时本返回值无意义，不得当成功结果。
 */
export declare function contract_namespace(): string;

/** 合同身份通道故障码投影：真实探测命名空间非空、修订号与序列化版本号为正；0 = Fine，非 0 = 结构化故障码。 */
export declare function contract_status(): number;

/** 合同修订号查询：接通核心 template::template_contract_revision()。 */
export declare function contract_revision(): number;

/** 序列化版本号查询：接通核心 template::template_serialization_version()。 */
export declare function serialization_version(): number;

/** 过滤器注册表成员查询。 */
export declare function registry_has_filter(name: string): boolean;

/** 函数注册表成员查询。 */
export declare function registry_has_function(name: string): boolean;

/** 测试注册表成员查询。 */
export declare function registry_has_test(name: string): boolean;

/** 渲染入口状态。3004 = ExportMissing。 */
export declare function render_status(): number;

/** 装配入口状态。3004 = ExportMissing。 */
export declare function assemble_status(): number;

/** 取消状态判定（Active=0 / Cancelled=1）。blocked：宿主取消通道未接通。 */
export declare function cancel_state_is_cancelled(state: number): boolean;
