namespace std.data.binary;

using std.data::{DataOutcome, data_outcome_failed, data_outcome_of};
using std.data.binary;
using std.diagnostic::{new_span, Span};
using std.types::{Option, Some, None};

# 输入终结状态：
# - `Complete`：声明帧的字节已全部可用；
# - `WaitingMore`：源尚未终结，帧载荷暂时不足，调用方应等待更多字节后重开；
# - `Truncated`：源已终结但帧载荷不完整，属确定截断，不得当作可恢复等待。
# 该状态由调用方根据源是否终结判定；有界帧打开后仍以父帧上界为准，不得等待越过上界。
enums DataInputState {
    Complete
    WaitingMore
    Truncated
}

# 判定一次帧打开是否可满足：`remaining` 为父帧当前剩余字节，`declared` 为帧声明长度，
# `streaming` 为源是否尚未终结。比较先于运算，不依赖回绕或截断。
micro data_frame_read_state(remaining: usize, declared: usize, streaming: bool) -> DataInputState {
    if declared <= remaining {
        return Complete
    }
    if streaming {
        return WaitingMore
    }
    return Truncated
}

# 帧身份：父帧视图基址/长度、检查点偏移、构建代数与帧树路径。
# 关闭时凭这套事实拒绝跨父、过期与跨代提交；路径是各层起始字节偏移序列，
# 诊断定位时配合主 span 使用。
structure DataFrameIdentity {
    parent_origin: DataByteSourceIdentity
    parent_base: usize
    parent_length: usize
    parent_offset: usize
    generation: u64
    path: [usize]
}

# A transaction keeps its own parent checkpoint. Opening a child does not
# update the caller's cursor. Replace that cursor only with a successful close.
structure DataByteReadFrame {
    parent_checkpoint: DataByteCursor
    identity: DataFrameIdentity
    closed: bool
    child: DataByteCursor
}

micro data_byte_read_frame_session(
    parent: DataByteCursor,
    generation: u64,
    path: [usize],
    length: usize
) -> DataOutcome<DataByteReadFrame> {
    let remaining: usize = parent.remaining()
    let start: usize = parent.view.base + parent.position()
    if length > remaining {
        let end: usize = start + remaining
        return data_outcome_failed<DataByteReadFrame>([
            codec_diagnostic_related(FRAME_LENGTH_EXCEEDS_PARENT, new_span(start, start), new_span(start, end))
        ])
    }
    let view: DataByteView = DataByteView { bytes: parent.view.bytes, base: start, length: length, origin: parent.view.origin }
    let identity: DataFrameIdentity = DataFrameIdentity {
        parent_origin: parent.view.origin,
        parent_base: parent.view.base,
        parent_length: parent.view.length,
        parent_offset: parent.position(),
        generation: generation,
        path: path
    }
    return data_outcome_of(DataByteReadFrame {
        parent_checkpoint: parent,
        identity: identity,
        closed: false,
        child: data_byte_cursor(view)
    })
}

# 既有公开入口：不携带会话代数与帧树路径，按代数 0、空路径打开；
# 需要跨父/跨代校验的调用方使用 `data_byte_read_frame_session` 并对照代数关闭。
micro data_byte_read_frame(parent: DataByteCursor, length: usize) -> DataOutcome<DataByteReadFrame> {
    return data_byte_read_frame_session(parent, 0, [], length)
}

imply DataByteReadFrame {
    micro position(self) -> usize {
        return self.child.position()
    }

    micro remaining(self) -> usize {
        return self.child.remaining()
    }

    # 帧树路径（各层起始字节偏移序列），只读。
    micro frame_path(self) -> [usize] {
        return self.identity.path
    }

    micro read_view(mut self, length: usize) -> DataOutcome<DataByteView> {
        return self.child.read_view(length)
    }

    micro read_u8(mut self) -> DataOutcome<u8> {
        return self.child.read_u8()
    }

    micro read_u16(mut self, endian: DataEndian) -> DataOutcome<u16> {
        return self.child.read_u16(endian)
    }

    micro read_u32(mut self, endian: DataEndian) -> DataOutcome<u32> {
        return self.child.read_u32(endian)
    }

    micro read_u64(mut self, endian: DataEndian) -> DataOutcome<u64> {
        return self.child.read_u64(endian)
    }

    # The format may explicitly retain this view for padding or extensions.
    micro read_trailing_bytes(mut self) -> DataOutcome<DataByteView> {
        return self.child.read_view(self.child.remaining())
    }

    # 重复提交：帧一旦关闭即不可再次提交。
    private micro duplicate_close_diag(self) -> Option<CodecDiagnostic> {
        if self.closed {
            return Some(FrameDuplicateClose)
        }
        return None
    }

    # 对照父帧校验身份：视图基址/长度不符为跨父提交；代数不符为跨代；
    # 父游标已越过检查点为过期检查点。任一不符结构化失败，不提交父位置。
    private micro verify_parent_diag(self, parent: DataByteCursor, generation: u64) -> Option<CodecDiagnostic> {
        if parent.view.origin != self.identity.parent_origin || parent.view.base != self.identity.parent_base || parent.view.length != self.identity.parent_length {
            return Some(FrameForeignParent)
        }
        if generation != self.identity.generation {
            return Some(FrameStaleCheckpoint)
        }
        if parent.position() != self.identity.parent_offset {
            return Some(FrameStaleCheckpoint)
        }
        return None
    }

    private micro unconsumed_tail_diag(self) -> Option<CodecDiagnostic> {
        if self.child.remaining() != 0 {
            return Some(FRAME_TRAILING_BYTES)
        }
        return None
    }

    # Closing requires a fully consumed child. The caller must abandon the
    # transaction rather than close it if a required field could not be read.
    # 不对照外部父帧的提交路径：凭打开时记录的检查点恢复父位置；重复关闭拒绝。
    micro finish(mut self) -> DataOutcome<DataByteCursor> {
        match self.duplicate_close_diag() {
            case Some(kind):
                let at: usize = self.identity.parent_base + self.identity.parent_offset
                return data_outcome_failed<DataByteCursor>([codec_diagnostic(kind, new_span(at, at))])
            case None: ()
        }
        match self.unconsumed_tail_diag() {
            case Some(kind):
                let start: usize = self.child.view.base + self.child.position()
                let remaining: usize = self.child.remaining()
                return data_outcome_failed<DataByteCursor>([
                    codec_diagnostic(kind, new_span(start, start + remaining))
                ])
            case None: ()
        }
        self.closed = true
        let mut parent: DataByteCursor = self.parent_checkpoint
        parent.offset = parent.offset + self.child.position()
        return data_outcome_of(parent)
    }

    # 对照当前父帧与代数关闭：跨父、跨代、过期检查点均拒绝；尾部未消费拒绝。
    # 成功后父游标恢复到子帧结束之后，且只提交本次已消费的字节数。
    micro finish_against(mut self, parent: DataByteCursor, generation: u64) -> DataOutcome<DataByteCursor> {
        match self.duplicate_close_diag() {
            case Some(kind):
                let at: usize = self.identity.parent_base + self.identity.parent_offset
                return data_outcome_failed<DataByteCursor>([codec_diagnostic(kind, new_span(at, at))])
            case None: ()
        }
        match self.verify_parent_diag(parent, generation) {
            case Some(kind):
                let at: usize = self.identity.parent_base + self.identity.parent_offset
                return data_outcome_failed<DataByteCursor>([codec_diagnostic(kind, new_span(at, at))])
            case None: ()
        }
        match self.unconsumed_tail_diag() {
            case Some(kind):
                let start: usize = self.child.view.base + self.child.position()
                let remaining: usize = self.child.remaining()
                return data_outcome_failed<DataByteCursor>([
                    codec_diagnostic(kind, new_span(start, start + remaining))
                ])
            case None: ()
        }
        self.closed = true
        let mut committed: DataByteCursor = parent
        committed.offset = self.identity.parent_offset + self.child.position()
        return data_outcome_of(committed)
    }
}
