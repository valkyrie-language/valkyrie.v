namespace std.memory;

⍝ A byte size and alignment requirement for storage. This is not a target
⍝ layout description: it contains no field offsets, ABI or tracing metadata.
structure Layout {
    bytes: usize,
    alignment: usize
}

imply Layout {
    micro is_valid(self) -> bool {
        if self.alignment == 0 { return false }
        return (self.alignment & (self.alignment - 1)) == 0
    }

    ⍝ Does available space cover count complete strides of this element?
    ⍝ The caller must separately guarantee the base has this alignment.
    micro fits_elements(self, count: usize, available: usize) -> bool {
        if !self.is_valid() { return false }
        if count == 0 { return true }
        if self.bytes == 0 { return true }
        let budget: usize = available / count
        # The largest aligned stride within this budget is always representable.
        let aligned_budget: usize = budget - (budget & (self.alignment - 1))
        return self.bytes <= aligned_budget
    }
}
