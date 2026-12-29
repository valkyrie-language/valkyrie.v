namespace std.data.text;

using std.text.{utf8};
using std.types.{Option, Some, None};

# 文本视图常用三种单位：UTF-8 字节、Unicode 标量、UTF-16 码元。
# 本文件只提供显式换算；所有换算在边界不合法或单位中部时返回 None。

micro text_coordinate_is_scalar_boundary(text: utf8, byte_offset: usize) -> bool {
    let length: usize = text.byte_length()
    if byte_offset > length {
        return false
    }
    if byte_offset == length {
        return true
    }
    let lead: u32 = text.byte_at(byte_offset) as u32
    return (lead & 0xC0) != 0x80
}

micro text_coordinate_scalar_length(text: utf8) -> usize {
    let length: usize = text.byte_length()
    let mut offset: usize = 0
    let mut scalars: usize = 0
    while offset < length {
        offset = offset + text.char_width_at(offset)
        scalars = scalars + 1
    }
    return scalars
}

micro text_coordinate_utf16_length(text: utf8) -> usize {
    let length: usize = text.byte_length()
    let mut offset: usize = 0
    let mut units: usize = 0
    while offset < length {
        let scalar: u32 = text.character_at_byte(offset) as u32
        if scalar > 0xFFFF {
            units = units + 2
        }
        else {
            units = units + 1
        }
        offset = offset + text.char_width_at(offset)
    }
    return units
}

micro text_coordinate_byte_to_scalar(text: utf8, byte_offset: usize) -> Option<usize> {
    if !text_coordinate_is_scalar_boundary(text, byte_offset) {
        return None
    }
    let mut offset: usize = 0
    let mut scalars: usize = 0
    while offset < byte_offset {
        offset = offset + text.char_width_at(offset)
        if offset > byte_offset {
            return None
        }
        scalars = scalars + 1
    }
    return Some(scalars)
}

micro text_coordinate_scalar_to_byte(text: utf8, scalar_offset: usize) -> Option<usize> {
    let length: usize = text.byte_length()
    let mut offset: usize = 0
    let mut scalars: usize = 0
    while scalars < scalar_offset {
        if offset >= length {
            return None
        }
        offset = offset + text.char_width_at(offset)
        scalars = scalars + 1
    }
    return Some(offset)
}

micro text_coordinate_byte_to_utf16(text: utf8, byte_offset: usize) -> Option<usize> {
    if !text_coordinate_is_scalar_boundary(text, byte_offset) {
        return None
    }
    let mut offset: usize = 0
    let mut units: usize = 0
    while offset < byte_offset {
        let scalar: u32 = text.character_at_byte(offset) as u32
        if scalar > 0xFFFF {
            units = units + 2
        }
        else {
            units = units + 1
        }
        offset = offset + text.char_width_at(offset)
        if offset > byte_offset {
            return None
        }
    }
    return Some(units)
}

# UTF-16 码元偏移落在代理对中间时拒绝，不向任一侧取整。
micro text_coordinate_utf16_to_byte(text: utf8, code_unit_offset: usize) -> Option<usize> {
    let length: usize = text.byte_length()
    let mut byte_offset: usize = 0
    let mut units: usize = 0
    while byte_offset < length {
        if units == code_unit_offset {
            return Some(byte_offset)
        }
        let scalar: u32 = text.character_at_byte(byte_offset) as u32
        let width_units: usize = if scalar > 0xFFFF { 2 } else { 1 }
        if width_units == 2 && code_unit_offset == units + 1 {
            return None
        }
        if units + width_units > code_unit_offset {
            return None
        }
        units = units + width_units
        byte_offset = byte_offset + text.char_width_at(byte_offset)
    }
    if units == code_unit_offset {
        return Some(byte_offset)
    }
    return None
}

# ---------- 名义坐标类型（禁止 UTF-8 字节、Unicode 标量、token 槽位与 trivia 槽位混用） ----------

structure TextByteOffset {
    value: usize
}

structure TextScalarCoordinate {
    value: usize
}

structure TokenSlotIndex {
    slot: usize
}

structure TriviaSlotIndex {
    slot: usize
}

micro new_text_byte_offset(value: usize) -> TextByteOffset { return TextByteOffset { value: value } }
micro new_text_scalar_coordinate(value: usize) -> TextScalarCoordinate { return TextScalarCoordinate { value: value } }
micro new_token_slot_index(slot: usize) -> TokenSlotIndex { return TokenSlotIndex { slot: slot } }
micro new_trivia_slot_index(slot: usize) -> TriviaSlotIndex { return TriviaSlotIndex { slot: slot } }

micro text_byte_offset_value(offset: TextByteOffset) -> usize { return offset.value }
micro text_scalar_coordinate_value(coord: TextScalarCoordinate) -> usize { return coord.value }
micro token_slot_index_value(slot: TokenSlotIndex) -> usize { return slot.slot }
micro trivia_slot_index_value(slot: TriviaSlotIndex) -> usize { return slot.slot }

# 名义 UTF-8 字节偏移 → 名义 Unicode 标量坐标：非标量边界返回 None。
micro text_byte_offset_to_scalar_coordinate(text: utf8, offset: TextByteOffset) -> Option<TextScalarCoordinate> {
    match text_coordinate_byte_to_scalar(text, offset.value) {
        case Some(scalars):
            return Some(TextScalarCoordinate { value: scalars })
        case None:
            return None
    }
}

# 名义 Unicode 标量坐标 → 名义 UTF-8 字节偏移：越界返回 None。
micro text_scalar_coordinate_to_byte_offset(text: utf8, coord: TextScalarCoordinate) -> Option<TextByteOffset> {
    let length: usize = text.byte_length()
    let mut byte_pos: usize = 0
    let mut remaining: usize = coord.value
    while remaining > 0 {
        if byte_pos >= length {
            return None
        }
        byte_pos = byte_pos + text.char_width_at(byte_pos)
        remaining = remaining - 1
    }
    if byte_pos > length {
        return None
    }
    return Some(TextByteOffset { value: byte_pos })
}
