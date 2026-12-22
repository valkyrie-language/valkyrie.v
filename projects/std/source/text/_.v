# std.text: 基础文本别名与便捷入口

namespace! std.text;

using std.types.{Option, Some, None, Result, Fine, Fail};
using std.primitive.{usize, isize};
using std.collection.{ArrayList};
using std.text.{AsciiText, Utf8Text, Utf16Text, Utf8DecodeError, Display, TextSpan};

type utf8 = Utf8Text;
type utf16 = Utf16Text;
type ascii = AsciiText;
