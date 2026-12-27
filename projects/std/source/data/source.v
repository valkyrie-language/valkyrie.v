namespace std.data;

using std.primitive.{usize};

using std.text.{utf8};

# 输入源身份：`label` 仅用于诊断展示，不参与缓存键；
# `content_digest` 是源内容的指纹，缓存键只认它。
structure DataSourceIdentity {
    label: utf8
    content_digest: usize
}
