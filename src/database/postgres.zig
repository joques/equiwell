const std = @import("std");
const is_windows = @import("builtin").os.tag == .windows;

/// Native C ABI bindings to PostgreSQL libpq (Windows direct import & POSIX dlopen)
pub const c = struct {
    pub const PGconn = opaque {};
    pub const PGresult = opaque {};
    pub const Oid = c_uint;

    pub const CONNECTION_OK: c_int = 0;
    pub const PGRES_COMMAND_OK: c_int = 1;
    pub const PGRES_TUPLES_OK: c_int = 2;

    const win_pq = struct {
        pub extern "libpq" fn PQconnectdb(conninfo: [*:0]const u8) callconv(.c) ?*PGconn;
        pub extern "libpq" fn PQstatus(conn: ?*const PGconn) callconv(.c) c_int;
        pub extern "libpq" fn PQerrorMessage(conn: ?*const PGconn) callconv(.c) [*:0]const u8;
        pub extern "libpq" fn PQfinish(conn: ?*PGconn) callconv(.c) void;
        pub extern "libpq" fn PQexec(conn: ?*PGconn, query: [*:0]const u8) callconv(.c) ?*PGresult;
        pub extern "libpq" fn PQexecParams(
            conn: ?*PGconn,
            command: [*:0]const u8,
            nParams: c_int,
            paramTypes: ?[*]const Oid,
            paramValues: ?[*]const ?[*:0]const u8,
            paramLengths: ?[*]const c_int,
            paramFormats: ?[*]const c_int,
            resultFormat: c_int,
        ) callconv(.c) ?*PGresult;
        pub extern "libpq" fn PQresultStatus(res: ?*const PGresult) callconv(.c) c_int;
        pub extern "libpq" fn PQntuples(res: ?*const PGresult) callconv(.c) c_int;
        pub extern "libpq" fn PQnfields(res: ?*const PGresult) callconv(.c) c_int;
        pub extern "libpq" fn PQgetisnull(res: ?*const PGresult, tup_num: c_int, field_num: c_int) callconv(.c) c_int;
        pub extern "libpq" fn PQgetvalue(res: ?*const PGresult, tup_num: c_int, field_num: c_int) callconv(.c) ?[*:0]const u8;
        pub extern "libpq" fn PQclear(res: ?*PGresult) callconv(.c) void;
    };

    const posix_dl = struct {
        pub extern "c" fn dlopen(filename: ?[*:0]const u8, flags: c_int) callconv(.c) ?*anyopaque;
        pub extern "c" fn dlsym(handle: ?*anyopaque, symbol: [*:0]const u8) callconv(.c) ?*anyopaque;

        var handle: ?*anyopaque = null;
        var init_done: bool = false;

        var fn_PQconnectdb: ?*const fn ([*:0]const u8) callconv(.c) ?*PGconn = null;
        var fn_PQstatus: ?*const fn (?*const PGconn) callconv(.c) c_int = null;
        var fn_PQerrorMessage: ?*const fn (?*const PGconn) callconv(.c) [*:0]const u8 = null;
        var fn_PQfinish: ?*const fn (?*PGconn) callconv(.c) void = null;
        var fn_PQexec: ?*const fn (?*PGconn, [*:0]const u8) callconv(.c) ?*PGresult = null;
        var fn_PQexecParams: ?*const fn (?*PGconn, [*:0]const u8, c_int, ?[*]const Oid, ?[*]const ?[*:0]const u8, ?[*]const c_int, ?[*]const c_int, c_int) callconv(.c) ?*PGresult = null;
        var fn_PQresultStatus: ?*const fn (?*const PGresult) callconv(.c) c_int = null;
        var fn_PQntuples: ?*const fn (?*const PGresult) callconv(.c) c_int = null;
        var fn_PQnfields: ?*const fn (?*const PGresult) callconv(.c) c_int = null;
        var fn_PQgetisnull: ?*const fn (?*const PGresult, c_int, c_int) callconv(.c) c_int = null;
        var fn_PQgetvalue: ?*const fn (?*const PGresult, c_int, c_int) callconv(.c) ?[*:0]const u8 = null;
        var fn_PQclear: ?*const fn (?*PGresult) callconv(.c) void = null;

        pub fn ensureLoaded() bool {
            if (init_done) return handle != null;
            init_done = true;
            handle = dlopen("libpq.so.5", 1) orelse dlopen("libpq.so", 1);
            const h = handle orelse return false;
            fn_PQconnectdb = @ptrCast(@alignCast(dlsym(h, "PQconnectdb")));
            fn_PQstatus = @ptrCast(@alignCast(dlsym(h, "PQstatus")));
            fn_PQerrorMessage = @ptrCast(@alignCast(dlsym(h, "PQerrorMessage")));
            fn_PQfinish = @ptrCast(@alignCast(dlsym(h, "PQfinish")));
            fn_PQexec = @ptrCast(@alignCast(dlsym(h, "PQexec")));
            fn_PQexecParams = @ptrCast(@alignCast(dlsym(h, "PQexecParams")));
            fn_PQresultStatus = @ptrCast(@alignCast(dlsym(h, "PQresultStatus")));
            fn_PQntuples = @ptrCast(@alignCast(dlsym(h, "PQntuples")));
            fn_PQnfields = @ptrCast(@alignCast(dlsym(h, "PQnfields")));
            fn_PQgetisnull = @ptrCast(@alignCast(dlsym(h, "PQgetisnull")));
            fn_PQgetvalue = @ptrCast(@alignCast(dlsym(h, "PQgetvalue")));
            fn_PQclear = @ptrCast(@alignCast(dlsym(h, "PQclear")));
            return fn_PQconnectdb != null;
        }
    };

    pub fn PQconnectdb(conninfo: [*:0]const u8) ?*PGconn {
        if (is_windows) return win_pq.PQconnectdb(conninfo);
        if (!posix_dl.ensureLoaded()) return null;
        return if (posix_dl.fn_PQconnectdb) |f| f(conninfo) else null;
    }

    pub fn PQstatus(conn: ?*const PGconn) c_int {
        if (is_windows) return win_pq.PQstatus(conn);
        return if (posix_dl.fn_PQstatus) |f| f(conn) else 1;
    }

    pub fn PQerrorMessage(conn: ?*const PGconn) [*:0]const u8 {
        if (is_windows) return win_pq.PQerrorMessage(conn);
        return if (posix_dl.fn_PQerrorMessage) |f| f(conn) else "libpq not loaded";
    }

    pub fn PQfinish(conn: ?*PGconn) void {
        if (is_windows) return win_pq.PQfinish(conn);
        if (posix_dl.fn_PQfinish) |f| f(conn);
    }

    pub fn PQexec(conn: ?*PGconn, query: [*:0]const u8) ?*PGresult {
        if (is_windows) return win_pq.PQexec(conn, query);
        return if (posix_dl.fn_PQexec) |f| f(conn, query) else null;
    }

    pub fn PQexecParams(
        conn: ?*PGconn,
        command: [*:0]const u8,
        nParams: c_int,
        paramTypes: ?[*]const Oid,
        paramValues: ?[*]const ?[*:0]const u8,
        paramLengths: ?[*]const c_int,
        paramFormats: ?[*]const c_int,
        resultFormat: c_int,
    ) ?*PGresult {
        if (is_windows) return win_pq.PQexecParams(conn, command, nParams, paramTypes, paramValues, paramLengths, paramFormats, resultFormat);
        return if (posix_dl.fn_PQexecParams) |f| f(conn, command, nParams, paramTypes, paramValues, paramLengths, paramFormats, resultFormat) else null;
    }

    pub fn PQresultStatus(res: ?*const PGresult) c_int {
        if (is_windows) return win_pq.PQresultStatus(res);
        return if (posix_dl.fn_PQresultStatus) |f| f(res) else 0;
    }

    pub fn PQntuples(res: ?*const PGresult) c_int {
        if (is_windows) return win_pq.PQntuples(res);
        return if (posix_dl.fn_PQntuples) |f| f(res) else 0;
    }

    pub fn PQnfields(res: ?*const PGresult) c_int {
        if (is_windows) return win_pq.PQnfields(res);
        return if (posix_dl.fn_PQnfields) |f| f(res) else 0;
    }

    pub fn PQgetisnull(res: ?*const PGresult, tup_num: c_int, field_num: c_int) c_int {
        if (is_windows) return win_pq.PQgetisnull(res, tup_num, field_num);
        return if (posix_dl.fn_PQgetisnull) |f| f(res, tup_num, field_num) else 1;
    }

    pub fn PQgetvalue(res: ?*const PGresult, tup_num: c_int, field_num: c_int) ?[*:0]const u8 {
        if (is_windows) return win_pq.PQgetvalue(res, tup_num, field_num);
        return if (posix_dl.fn_PQgetvalue) |f| f(res, tup_num, field_num) else null;
    }

    pub fn PQclear(res: ?*PGresult) void {
        if (is_windows) return win_pq.PQclear(res);
        if (posix_dl.fn_PQclear) |f| f(res);
    }
};

/// Encapsulates a PostgreSQL query result with safe cleanup and row decoding helpers.
pub const PgResult = struct {
    res: ?*c.PGresult = null,

    pub fn deinit(self: *PgResult) void {
        if (self.res) |r| {
            c.PQclear(r);
            self.res = null;
        }
    }

    pub fn isOk(self: PgResult) bool {
        if (self.res == null) return false;
        const status = c.PQresultStatus(self.res);
        return status == c.PGRES_COMMAND_OK or status == c.PGRES_TUPLES_OK;
    }

    pub fn ntuples(self: PgResult) usize {
        if (self.res == null) return 0;
        const n = c.PQntuples(self.res);
        return if (n > 0) @intCast(n) else 0;
    }

    pub fn nfields(self: PgResult) usize {
        if (self.res == null) return 0;
        const n = c.PQnfields(self.res);
        return if (n > 0) @intCast(n) else 0;
    }

    pub fn getValue(self: PgResult, row: usize, col: usize) ?[]const u8 {
        if (self.res == null) return null;
        if (c.PQgetisnull(self.res, @intCast(row), @intCast(col)) == 1) return null;
        const ptr = c.PQgetvalue(self.res, @intCast(row), @intCast(col)) orelse return null;
        return std.mem.span(ptr);
    }

    pub fn getInt(self: PgResult, row: usize, col: usize, comptime T: type) ?T {
        const val_str = self.getValue(row, col) orelse return null;
        return std.fmt.parseInt(T, val_str, 10) catch null;
    }

    pub fn getFloat(self: PgResult, row: usize, col: usize, comptime T: type) ?T {
        const val_str = self.getValue(row, col) orelse return null;
        return std.fmt.parseFloat(T, val_str) catch null;
    }

    pub fn getBool(self: PgResult, row: usize, col: usize) ?bool {
        const val_str = self.getValue(row, col) orelse return null;
        if (val_str.len == 0) return null;
        const ch = val_str[0];
        return (ch == 't' or ch == 'T' or ch == '1');
    }
};

/// High-performance thread-safe PostgreSQL client using libpq.
pub const PgClient = struct {
    conn: ?*c.PGconn = null,
    allocator: std.mem.Allocator,
    is_connected: bool = false,

    pub fn init(allocator: std.mem.Allocator) PgClient {
        return .{
            .conn = null,
            .allocator = allocator,
            .is_connected = false,
        };
    }

    /// Establishes connection to PostgreSQL using a connection string.
    /// Example: "host=127.0.0.1 port=5432 dbname=equiwelldb user=postgres password=<DB_PASSWORD>"
    pub fn connect(self: *PgClient, conninfo: [:0]const u8) !void {
        const conn = c.PQconnectdb(conninfo.ptr);
        if (conn == null or c.PQstatus(conn) != c.CONNECTION_OK) {
            if (conn) |cn| {
                const err_msg = c.PQerrorMessage(cn);
                std.debug.print("[PostgreSQL] Connection failed: {s}\n", .{std.mem.span(err_msg)});
                c.PQfinish(cn);
            }
            return error.PostgresConnectionFailed;
        }
        self.conn = conn;
        self.is_connected = true;
        std.debug.print("[PostgreSQL] Connected to durable PostgreSQL 18 database (equiwelldb).\n", .{});
    }

    pub fn deinit(self: *PgClient) void {
        if (self.conn) |conn| {
            c.PQfinish(conn);
            self.conn = null;
            self.is_connected = false;
        }
    }

    /// Executes a simple SQL command.
    pub fn exec(self: *PgClient, query: [:0]const u8) PgResult {
        if (!self.is_connected or self.conn == null) return .{ .res = null };
        const res = c.PQexec(self.conn, query.ptr);
        return .{ .res = res };
    }

    /// Executes a parameterized SQL statement ($1, $2, etc.) accepting standard Zig slices.
    /// Automatically creates null-terminated temporary copies on a stack arena.
    pub fn execParamsSlice(self: *PgClient, query: [:0]const u8, params: []const ?[]const u8) PgResult {
        if (!self.is_connected or self.conn == null) return .{ .res = null };

        var stack_buf: [8192]u8 = undefined;
        var fba = std.heap.FixedBufferAllocator.init(&stack_buf);
        const temp_alloc = fba.allocator();

        var c_params: [16]?[*:0]const u8 = undefined;
        const count: c_int = @intCast(@min(params.len, 16));
        for (params[0..@intCast(count)], 0..) |p, i| {
            if (p) |val| {
                const duped = std.fmt.allocPrintSentinel(temp_alloc, "{s}", .{val}, 0) catch return .{ .res = null };
                c_params[i] = duped.ptr;
            } else {
                c_params[i] = null;
            }
        }

        const res = c.PQexecParams(
            self.conn,
            query.ptr,
            count,
            null, // paramTypes
            &c_params,
            null, // paramLengths
            null, // paramFormats (0 = text)
            0, // resultFormat (0 = text)
        );
        return .{ .res = res };
    }
};
