namespace std.data.text;

using std.data.text;
using std.collection.{ArrayList};
using std.data.text.{DataToken};
using std.diagnostic.{Span};
using std.types.{Option, Some, None};

# 词法流：一次扫描产出的有序 token 快照视图。
#
# - `tokens` 保留完整有序序列（无损）；不复制词素文本，词素按 span 从源切回。
# - 两个通道用槽位下标表示：`significant_slots`（语法消费的通道）与
#   `trivia_slots`（空白、注释等不参与语法但必须保留的通道）。
# - 两个通道都是升序且互不相交，并恰好划分全部槽位；这是流构造后的不变量。
structure TokenStream<K> {
    tokens: [DataToken<K>]
    significant_slots: [usize]
    trivia_slots: [usize]
}

micro token_stream<K>(tokens: [DataToken<K>], is_trivia: micro(DataToken<K>) -> bool) -> TokenStream<K> {
    let mut significant: ArrayList<usize> = ArrayList::new(tokens.length())
    let mut trivia: ArrayList<usize> = ArrayList::new(0)
    let mut index: usize = 0
    while index < tokens.length() {
        let token: DataToken<K> = tokens⁅index⁆
        if is_trivia(token) {
            trivia.push(index)
        }
        else {
            significant.push(index)
        }
        index = index + 1
    }
    return TokenStream {
        tokens: tokens,
        significant_slots: significant.to_array(),
        trivia_slots: trivia.to_array()
    }
}

micro token_stream_length<K>(stream: TokenStream<K>) -> usize {
    return stream.tokens.length()
}

micro token_stream_significant_length<K>(stream: TokenStream<K>) -> usize {
    return stream.significant_slots.length()
}

micro token_stream_trivia_length<K>(stream: TokenStream<K>) -> usize {
    return stream.trivia_slots.length()
}

micro token_stream_token_at<K>(stream: TokenStream<K>, slot: usize) -> Option<DataToken<K>> {
    if slot >= stream.tokens.length() {
        return None
    }
    return Some(stream.tokens⁅slot⁆)
}

micro token_stream_slot_is_trivia<K>(stream: TokenStream<K>, slot: usize) -> bool {
    let mut index: usize = 0
    while index < stream.trivia_slots.length() {
        if stream.trivia_slots⁅index⁆ == slot {
            return true
        }
        index = index + 1
    }
    return false
}

micro token_stream_significant_tokens<K>(stream: TokenStream<K>) -> [DataToken<K>] {
    let mut result: ArrayList<DataToken<K>> = ArrayList::new(stream.significant_slots.length())
    let mut index: usize = 0
    while index < stream.significant_slots.length() {
        let slot: usize = stream.significant_slots⁅index⁆
        if slot < stream.tokens.length() {
            result.push(stream.tokens⁅slot⁆)
        }
        index = index + 1
    }
    return result.to_array()
}

micro token_stream_trivia_tokens<K>(stream: TokenStream<K>) -> [DataToken<K>] {
    let mut result: ArrayList<DataToken<K>> = ArrayList::new(stream.trivia_slots.length())
    let mut index: usize = 0
    while index < stream.trivia_slots.length() {
        let slot: usize = stream.trivia_slots⁅index⁆
        if slot < stream.tokens.length() {
            result.push(stream.tokens⁅slot⁆)
        }
        index = index + 1
    }
    return result.to_array()
}

# 落在某个源区间 [span.start, span.end] 内的 trivia token（按流顺序）。
micro token_stream_trivia_in<K>(stream: TokenStream<K>, span: Span) -> [DataToken<K>] {
    let mut result: ArrayList<DataToken<K>> = ArrayList::new(0)
    let mut index: usize = 0
    while index < stream.trivia_slots.length() {
        let slot: usize = stream.trivia_slots⁅index⁆
        if slot < stream.tokens.length() {
            let token: DataToken<K> = stream.tokens⁅slot⁆
            if token.span.start >= span.start && token.span.end <= span.end {
                result.push(token)
            }
        }
        index = index + 1
    }
    return result.to_array()
}

# 通道完整性：有序且全部槽位恰好归属一个通道。
micro token_stream_is_partitioned<K>(stream: TokenStream<K>) -> bool {
    let total: usize = stream.tokens.length()
    if stream.significant_slots.length() + stream.trivia_slots.length() != total {
        return false
    }
    let mut seen: ArrayList<u8> = ArrayList::new(total)
    let mut index: usize = 0
    while index < total {
        seen.push(0)
        index = index + 1
    }
    let mut s: usize = 0
    while s < stream.significant_slots.length() {
        let slot: usize = stream.significant_slots⁅s⁆
        if slot >= total || seen⁅slot⁆ != 0 {
            return false
        }
        seen⁅slot⁆ = 1
        if s > 0 && slot <= stream.significant_slots⁅s - 1⁆ {
            return false
        }
        s = s + 1
    }
    let mut t: usize = 0
    while t < stream.trivia_slots.length() {
        let slot: usize = stream.trivia_slots⁅t⁆
        if slot >= total || seen⁅slot⁆ != 0 {
            return false
        }
        seen⁅slot⁆ = 1
        if t > 0 && slot <= stream.trivia_slots⁅t - 1⁆ {
            return false
        }
        t = t + 1
    }
    return true
}

structure TokenStreamCheckpoint {
    slot: usize
}

class TokenStreamCursor<K> {
    _stream: TokenStream<K>
    _slot: usize
}

micro token_stream_cursor<K>(stream: TokenStream<K>) -> TokenStreamCursor<K> {
    return TokenStreamCursor {
        _stream: stream,
        _slot: 0
    }
}

imply TokenStreamCursor<K> {
    micro stream(self) -> TokenStream<K> {
        return self._stream
    }

    micro position(self) -> usize {
        return self._slot
    }

    micro at_end(self) -> bool {
        return self._slot >= self._stream.tokens.length()
    }

    # 原始序列当前 token（不分通道）。
    micro current(self) -> Option<DataToken<K>> {
        if self._slot >= self._stream.tokens.length() {
            return None
        }
        return Some(self._stream.tokens⁅self._slot⁆)
    }

    micro advance(mut self) -> Option<DataToken<K>> {
        if self._slot >= self._stream.tokens.length() {
            return None
        }
        let token: DataToken<K> = self._stream.tokens⁅self._slot⁆
        self._slot = self._slot + 1
        return Some(token)
    }

    # 语法通道：跳过 trivia 并前进到下一个有效 token。
    micro next_significant(mut self) -> Option<DataToken<K>> {
        while self._slot < self._stream.tokens.length() && token_stream_slot_is_trivia(self._stream, self._slot) {
            self._slot = self._slot + 1
        }
        return self.advance()
    }

    # trivia 通道：前进到下一个 trivia token。
    micro next_trivia(mut self) -> Option<DataToken<K>> {
        while self._slot < self._stream.tokens.length() {
            if token_stream_slot_is_trivia(self._stream, self._slot) {
                return self.advance()
            }
            self._slot = self._slot + 1
        }
        return None
    }

    micro checkpoint(self) -> TokenStreamCheckpoint {
        return TokenStreamCheckpoint {
            slot: self._slot
        }
    }

    micro restore(mut self, checkpoint: TokenStreamCheckpoint) -> unit {
        let total: usize = self._stream.tokens.length()
        if checkpoint.slot <= total {
            self._slot = checkpoint.slot
        }
    }

    # 连续槽位切片 [start, stop)；按原顺序返回，越界部分被收敛。
    micro slice(self, start: usize, stop: usize) -> [DataToken<K>] {
        let total: usize = self._stream.tokens.length()
        let mut begin: usize = start
        let mut end: usize = stop
        if begin > total {
            begin = total
        }
        if end > total {
            end = total
        }
        if end < begin {
            end = begin
        }
        let mut result: ArrayList<DataToken<K>> = ArrayList::new(end - begin)
        let mut index: usize = begin
        while index < end {
            result.push(self._stream.tokens⁅index⁆)
            index = index + 1
        }
        return result.to_array()
    }
}