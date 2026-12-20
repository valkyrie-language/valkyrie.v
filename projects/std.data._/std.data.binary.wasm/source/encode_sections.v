namespace std.data.binary.wasm;

using std.data.binary.codec::{DataByteWriter, DataByteSink, data_byte_writer};
using std.data::{data_outcome_value_or};

# BIN4 共用字节层抽查：Wasm 变长节与自定义节通过统一字节写出路径生成。
# 长度一律使用最短 ULEB128 编码；负载跨越 127/128 与 16383/16384 边界时，
# 节长度与后续节起点必须由同一写出路径推导，不手工拼接或截断。

micro wasm_uleb128_u32_bytes(value: u32) -> [u8] {
    let mut writer: DataByteWriter = data_byte_writer(5)
    let mut remaining: u32 = value
    let mut more: bool = true
    while more {
        let low: u32 = remaining % 128
        remaining = remaining / 128
        if remaining == 0 {
            writer.write_u8(low as u8)
            more = false
        }
        else {
            writer.write_u8((low + 128) as u8)
        }
    }
    return data_outcome_value_or(writer.finish(), [])
}

micro wasm_custom_section_bytes(name: utf8, payload: [u8]) -> [u8] {
    let name_bytes: [u8] = name.bytes()
    let name_length: [u8] = wasm_uleb128_u32_bytes(name_bytes.length() as u32)
    let mut content_writer: DataByteWriter = data_byte_writer(0)
    content_writer.write_bytes(name_length)
    content_writer.write_bytes(name_bytes)
    content_writer.write_bytes(payload)
    let content: [u8] = data_outcome_value_or(content_writer.finish(), [])
    let content_length: [u8] = wasm_uleb128_u32_bytes(content.length() as u32)

    let mut writer: DataByteWriter = data_byte_writer(0)
    writer.write_u8(0 as u8)
    writer.write_bytes(content_length)
    writer.write_bytes(content)
    return data_outcome_value_or(writer.finish(), [])
}

micro wasm_module_with_custom_section(name: utf8, payload: [u8]) -> [u8] {
    let section: [u8] = wasm_custom_section_bytes(name, payload)
    let mut writer: DataByteWriter = data_byte_writer(0)
    writer.write_u8(0 as u8)
    writer.write_u8(0x61 as u8)
    writer.write_u8(0x73 as u8)
    writer.write_u8(0x6D as u8)
    writer.write_u8(1 as u8)
    writer.write_u8(0 as u8)
    writer.write_u8(0 as u8)
    writer.write_u8(0 as u8)
    writer.write_bytes(section)
    return data_outcome_value_or(writer.finish(), [])
}
