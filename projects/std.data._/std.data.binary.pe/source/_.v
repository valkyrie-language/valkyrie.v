namespace std.data.binary.pe;

using std.data.binary.pe;

using std.collection::{ArrayList};
class PeByteWriter {
    bytes: ArrayList<u8>
}

imply PeByteWriter {
    micro position(self) -> usize {
        return self.bytes.length()
    }

    micro push_u8(mut self, value: u8) -> unit {
        self.bytes.push(value)
    }

    micro push_u16_le(mut self, value: u16) -> unit {
        self.bytes.push((value & 255 as u16) as u8)
        self.bytes.push(((value >> 8) & 255 as u16) as u8)
    }

    micro push_u32_le(mut self, value: u32) -> unit {
        self.bytes.push((value & 255 as u32) as u8)
        self.bytes.push(((value >> 8) & 255 as u32) as u8)
        self.bytes.push(((value >> 16) & 255 as u32) as u8)
        self.bytes.push(((value >> 24) & 255 as u32) as u8)
    }

    micro push_u64_le(mut self, value: u64) -> unit {
        self.bytes.push((value & 255 as u64) as u8)
        self.bytes.push(((value >> 8) & 255 as u64) as u8)
        self.bytes.push(((value >> 16) & 255 as u64) as u8)
        self.bytes.push(((value >> 24) & 255 as u64) as u8)
        self.bytes.push(((value >> 32) & 255 as u64) as u8)
        self.bytes.push(((value >> 40) & 255 as u64) as u8)
        self.bytes.push(((value >> 48) & 255 as u64) as u8)
        self.bytes.push(((value >> 56) & 255 as u64) as u8)
    }

    micro push_bytes(mut self, bytes: [u8]) -> unit {
        let mut index: usize = 0
        while index < bytes.length() {
            self.bytes.push(bytes⁅index⁆)
            index = index + 1
        }
    }

    micro read_u32_le(self, offset: usize) -> u32 {
        let b0: u32 = self.bytes⁅offset⁆ as u32
        let b1: u32 = self.bytes⁅offset + 1⁆ as u32
        let b2: u32 = self.bytes⁅offset + 2⁆ as u32
        let b3: u32 = self.bytes⁅offset + 3⁆ as u32
        return b0 | (b1 << 8) | (b2 << 16) | (b3 << 24)
    }

    micro read_u64_le(self, offset: usize) -> u64 {
        let low: u64 = self.read_u32_le(offset) as u64
        let high: u64 = self.read_u32_le(offset + 4) as u64
        return low | (high << 32)
    }

    micro patch_u16_le(mut self, offset: usize, value: u16) -> unit {
        self.bytes⁅offset⁆ = (value & 255 as u16) as u8
        self.bytes⁅offset + 1⁆ = ((value >> 8) & 255 as u16) as u8
    }

    micro patch_u32_le(mut self, offset: usize, value: u32) -> unit {
        self.bytes⁅offset⁆ = (value & 255 as u32) as u8
        self.bytes⁅offset + 1⁆ = ((value >> 8) & 255 as u32) as u8
        self.bytes⁅offset + 2⁆ = ((value >> 16) & 255 as u32) as u8
        self.bytes⁅offset + 3⁆ = ((value >> 24) & 255 as u32) as u8
    }

    micro patch_u64_le(mut self, offset: usize, value: u64) -> unit {
        self.patch_u32_le(offset, (value & 0xFFFFFFFF as u64) as u32)
        self.patch_u32_le(offset + 4, ((value >> 32) & 0xFFFFFFFF as u64) as u32)
    }

    micro finish(self) -> [u8] {
        return self.bytes.to_array()
    }
}

micro pe_byte_writer() -> PeByteWriter {
    return PeByteWriter { bytes: ArrayList::new(0) }
}

micro pe_write_text_bytes(mut writer: PeByteWriter, text: utf8) -> unit {
    let repr: [u8] = text.bytes()
    let mut index: usize = 0
    while index < repr.length() {
        writer.push_u8(repr⁅index⁆)
        index = index + 1
    }
}

micro pe_write_nul_string(mut writer: PeByteWriter, text: utf8) -> unit {
    pe_write_text_bytes(writer, text)
    writer.push_u8(0 as u8)
}

micro pe_write_section_header(
    mut writer: PeByteWriter,
    name: utf8,
    virtual_size: u32,
    virtual_address: u32,
    raw_size: u32,
    raw_pointer: u32,
    characteristics: u32
) -> unit {
    pe_write_text_bytes(writer, name)
    let mut pad: usize = 8 - name.byte_length()
    while pad > 0 {
        writer.push_u8(0 as u8)
        pad = pad - 1
    }
    writer.push_u32_le(virtual_size)
    writer.push_u32_le(virtual_address)
    writer.push_u32_le(raw_size)
    writer.push_u32_le(raw_pointer)
    writer.push_u32_le(0 as u32)
    writer.push_u32_le(0 as u32)
    writer.push_u16_le(0 as u16)
    writer.push_u16_le(0 as u16)
    writer.push_u32_le(characteristics)
}

micro pe_pad_to(mut writer: PeByteWriter, target: usize) -> unit {
    while writer.position() < target {
        writer.push_u8(0 as u8)
    }
}


