namespace math.word;

# The two ABI types belong to this library. Sharing a representation does not
# give a caller implicit access to the operations or change its type identity.
[primitive(integer.unsigned(64))]
structure WordBits {}

[primitive(logic.boolean())]
structure WordPredicate {}

[c("math_word_v0.dll", "word_equal_v0")]
micro word_equal(left: WordBits, right: WordBits) -> WordPredicate

[c("math_word_v0.dll", "word_unsigned_less_v0")]
micro word_unsigned_less(left: WordBits, right: WordBits) -> WordPredicate
