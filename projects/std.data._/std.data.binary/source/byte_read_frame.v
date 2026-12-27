namespace std.data.binary;

using std.data::{DataOutcome, data_outcome_failed, data_outcome_of};
using std.data.binary;
using std.diagnostic::{new_span};

# A transaction keeps its own parent checkpoint. Opening a child does not
# update the caller's cursor. Replace that cursor only with a successful close.
structure DataByteReadFrame {
    _parent_checkpoint: DataByteCursor
    _child: DataByteCursor
}

micro data_byte_read_frame(parent: DataByteCursor, length: usize) -> DataOutcome<DataByteReadFrame> {
    let remaining: usize = parent.remaining()
    let start: usize = parent.view.base + parent.position()
    if length > remaining {
        return data_outcome_failed<DataByteReadFrame>([
            codec_diagnostic_related(FRAME_LENGTH_EXCEEDS_PARENT, new_span(start, start), new_span(start, start + remaining))
        ])
    }
    let view: DataByteView = DataByteView { bytes: parent.view.bytes, base: start, length: length }
    return data_outcome_of(DataByteReadFrame { _parent_checkpoint: parent, _child: data_byte_cursor(view) })
}

imply DataByteReadFrame {
    micro read_view(mut self, length: usize) -> DataOutcome<DataByteView> {
        return self._child.read_view(length)
    }

    micro read_u8(mut self) -> DataOutcome<u8> {
        return self._child.read_u8()
    }

    micro read_u32(mut self, endian: DataEndian) -> DataOutcome<u32> {
        return self._child.read_u32(endian)
    }

    micro remaining(self) -> usize {
        return self._child.remaining()
    }

    # The format may explicitly retain this view for padding or extensions.
    micro read_trailing_bytes(mut self) -> DataOutcome<DataByteView> {
        return self._child.read_view(self._child.remaining())
    }

    # Closing requires a fully consumed child. The caller must abandon the
    # transaction rather than close it if a required field could not be read.
    micro finish(self) -> DataOutcome<DataByteCursor> {
        let remaining: usize = self._child.remaining()
        if remaining != 0 {
            let start: usize = self._child.view.base + self._child.position()
            return data_outcome_failed<DataByteCursor>([
                codec_diagnostic(FRAME_TRAILING_BYTES, new_span(start, start + remaining))
            ])
        }
        let mut parent: DataByteCursor = self._parent_checkpoint
        parent.offset = parent.offset + self._child.position()
        return data_outcome_of(parent)
    }
}
