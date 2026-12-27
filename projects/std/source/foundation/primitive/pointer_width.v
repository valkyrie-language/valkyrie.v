namespace std.primitive;

using std.primitive;

<% match arch %>
    <% case "x86" %>
type usize = u32;
type isize = i32;
    <% case "arm" %>
type usize = u32;
type isize = i32;
    <% case "riscv32" %>
type usize = u32;
type isize = i32;
    <% case "wasm32" %>
type usize = u32;
type isize = i32;
    <% case "wasi" %>
type usize = u32;
type isize = i32;
    <% else %>
type usize = u64;
type isize = i64;
<% end match %>
