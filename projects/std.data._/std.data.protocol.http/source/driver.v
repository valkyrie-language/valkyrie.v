namespace std.data.protocol.http;

using std.io.{Reader, Writer, IoError};

using std.types.{Result, Fine, Fail};

# ── 客户端组合（一次请求-响应往返）────────────────────────────────────

# 在双向字节流上完成一次请求-响应交换。连接由调用方持有并负责生命周期
# （`close` 归资源所有者，本层不接管）；需要读无实体响应时用
# `write_request` + `read_response_head_only` 自行组合。
micro exchange<C>(mut connection: C, request: HttpRequest) -> Result<HttpResponse, HttpError>
    where C: Reader + Writer
{
    let send: Option<HttpError> = write_request(connection, request)
    if send.is_some() {
        return Fail { error: send.unwrap() }
    }
    # `Writer` 合同允许写入成功但字节仍滞留写者缓冲；必须先压刷落底
    # 再读响应，否则对合法缓冲连接（`BufferedWriter` 包装）请求永不发出。
    let drain: Option<IoError> = connection.flush()
    if drain.is_some() {
        return Fail { error: Transport { error: drain.unwrap() } }
    }
    return read_response(connection)
}

micro get<C>(mut connection: C, host: utf8, target: utf8) -> Result<HttpResponse, HttpError>
    where C: Reader + Writer
{
    return exchange(connection, request_new(Get, host, target))
}

micro post<C>(mut connection: C, host: utf8, target: utf8, body: [u8]) -> Result<HttpResponse, HttpError>
    where C: Reader + Writer
{
    return exchange(connection, request_with_body(Post, host, target, body))
}

micro put<C>(mut connection: C, host: utf8, target: utf8, body: [u8]) -> Result<HttpResponse, HttpError>
    where C: Reader + Writer
{
    return exchange(connection, request_with_body(Put, host, target, body))
}

micro delete<C>(mut connection: C, host: utf8, target: utf8) -> Result<HttpResponse, HttpError>
    where C: Reader + Writer
{
    return exchange(connection, request_new(Delete, host, target))
}
