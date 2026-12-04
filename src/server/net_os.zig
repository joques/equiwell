const std = @import("std");
const builtin = @import("builtin");

pub const is_windows = builtin.os.tag == .windows;

pub const SOCKET = if (is_windows) usize else c_int;
pub const INVALID_SOCKET: SOCKET = if (is_windows) ~@as(usize, 0) else -1;
pub const SOCKET_ERROR: i32 = -1;

pub const sockaddr_in = extern struct {
    sin_family: u16 = 2, // AF_INET
    sin_port: u16,
    sin_addr: u32,
    sin_zero: [8]u8 = [_]u8{ 0, 0, 0, 0, 0, 0, 0, 0 },
};

var shutdown_flag: std.atomic.Value(bool) = std.atomic.Value(bool).init(false);
var master_listener_socket: std.atomic.Value(SOCKET) = std.atomic.Value(SOCKET).init(INVALID_SOCKET);

const win = struct {
    pub const SOL_SOCKET: i32 = 0xffff;
    pub const SO_REUSEADDR: i32 = 0x0004;
    pub const SO_RCVTIMEO: i32 = 0x1006;
    pub const SO_SNDTIMEO: i32 = 0x1005;

    pub const WSADATA = extern struct {
        wVersion: u16,
        wHighVersion: u16,
        szDescription: [257]u8,
        szSystemStatus: [129]u8,
        iMaxSockets: u16,
        iMaxUdpDg: u16,
        lpVendorInfo: ?*u8,
    };

    pub const PHANDLER_ROUTINE = *const fn (dwCtrlType: u32) callconv(std.builtin.CallingConvention.winapi) i32;

    pub extern "ws2_32" fn WSAStartup(wVersionRequired: u16, lpWSAData: *WSADATA) callconv(std.builtin.CallingConvention.winapi) i32;
    pub extern "ws2_32" fn WSACleanup() callconv(std.builtin.CallingConvention.winapi) i32;
    pub extern "ws2_32" fn socket(af: i32, type_: i32, protocol: i32) callconv(std.builtin.CallingConvention.winapi) usize;
    pub extern "ws2_32" fn bind(s: usize, name: *const anyopaque, namelen: i32) callconv(std.builtin.CallingConvention.winapi) i32;
    pub extern "ws2_32" fn listen(s: usize, backlog: i32) callconv(std.builtin.CallingConvention.winapi) i32;
    pub extern "ws2_32" fn accept(s: usize, addr: ?*anyopaque, addrlen: ?*i32) callconv(std.builtin.CallingConvention.winapi) usize;
    pub extern "ws2_32" fn recv(s: usize, buf: [*]u8, len: i32, flags: i32) callconv(std.builtin.CallingConvention.winapi) i32;
    pub extern "ws2_32" fn send(s: usize, buf: [*]const u8, len: i32, flags: i32) callconv(std.builtin.CallingConvention.winapi) i32;
    pub extern "ws2_32" fn shutdown(s: usize, how: i32) callconv(std.builtin.CallingConvention.winapi) i32;
    pub extern "ws2_32" fn closesocket(s: usize) callconv(std.builtin.CallingConvention.winapi) i32;
    pub extern "ws2_32" fn setsockopt(s: usize, level: i32, optname: i32, optval: [*]const u8, optlen: i32) callconv(std.builtin.CallingConvention.winapi) i32;

    pub extern "kernel32" fn CreateSemaphoreW(lpAttributes: ?*anyopaque, lInitialCount: i32, lMaximumCount: i32, lpName: ?[*:0]const u16) callconv(std.builtin.CallingConvention.winapi) ?*anyopaque;
    pub extern "kernel32" fn WaitForSingleObject(hHandle: *anyopaque, dwMilliseconds: u32) callconv(std.builtin.CallingConvention.winapi) u32;
    pub extern "kernel32" fn ReleaseSemaphore(hSemaphore: *anyopaque, lReleaseCount: i32, lpPreviousCount: ?*i32) callconv(std.builtin.CallingConvention.winapi) i32;
    pub extern "kernel32" fn CloseHandle(hObject: *anyopaque) callconv(std.builtin.CallingConvention.winapi) i32;
    pub extern "kernel32" fn SetConsoleCtrlHandler(HandlerRoutine: ?PHANDLER_ROUTINE, Add: i32) callconv(std.builtin.CallingConvention.winapi) i32;
    pub extern "kernel32" fn Sleep(dwMilliseconds: u32) callconv(std.builtin.CallingConvention.winapi) void;

    pub fn consoleCtrlHandler(dwCtrlType: u32) callconv(std.builtin.CallingConvention.winapi) i32 {
        _ = dwCtrlType;
        NetOs.requestShutdown();
        return 1; // Handled: allow main thread to drain workers and exit cleanly
    }
};

const posix = struct {
    pub const SOL_SOCKET: c_int = 1;
    pub const SO_REUSEADDR: c_int = 2;
    pub const SO_RCVTIMEO: c_int = 20;
    pub const SO_SNDTIMEO: c_int = 21;
    pub const MSG_NOSIGNAL: c_int = if (builtin.os.tag == .linux) 0x4000 else 0;
    pub const SIGINT: c_int = 2;
    pub const SIGTERM: c_int = 15;

    pub const timeval = extern struct {
        tv_sec: isize,
        tv_usec: isize,
    };

    pub const sem_t = extern struct {
        data: [4]usize align(8) = .{ 0, 0, 0, 0 },
    };

    pub const sighandler_t = ?*const fn (sig: c_int) callconv(.c) void;

    pub extern "c" fn socket(domain: c_int, sock_type: c_int, protocol: c_int) callconv(.c) c_int;
    pub extern "c" fn bind(sockfd: c_int, addr: *const anyopaque, addrlen: u32) callconv(.c) c_int;
    pub extern "c" fn listen(sockfd: c_int, backlog: c_int) callconv(.c) c_int;
    pub extern "c" fn accept(sockfd: c_int, addr: ?*anyopaque, addrlen: ?*u32) callconv(.c) c_int;
    pub extern "c" fn recv(sockfd: c_int, buf: [*]u8, len: usize, flags: c_int) callconv(.c) isize;
    pub extern "c" fn send(sockfd: c_int, buf: [*]const u8, len: usize, flags: c_int) callconv(.c) isize;
    pub extern "c" fn shutdown(sockfd: c_int, how: c_int) callconv(.c) c_int;
    pub extern "c" fn close(fd: c_int) callconv(.c) c_int;
    pub extern "c" fn setsockopt(sockfd: c_int, level: c_int, optname: c_int, optval: *const anyopaque, optlen: u32) callconv(.c) c_int;

    pub extern "c" fn sem_init(sem: *sem_t, pshared: c_int, value: c_uint) callconv(.c) c_int;
    pub extern "c" fn sem_wait(sem: *sem_t) callconv(.c) c_int;
    pub extern "c" fn sem_post(sem: *sem_t) callconv(.c) c_int;
    pub extern "c" fn sem_destroy(sem: *sem_t) callconv(.c) c_int;
    pub extern "c" fn signal(signum: c_int, handler: sighandler_t) callconv(.c) sighandler_t;
    pub extern "c" fn usleep(usec: u32) callconv(.c) c_int;

    pub fn signalHandler(sig: c_int) callconv(.c) void {
        _ = sig;
        NetOs.requestShutdown();
    }
};

/// Cross-platform OS kernel semaphore for bounded worker pools.
pub const OsSemaphore = struct {
    handle: if (is_windows) *anyopaque else posix.sem_t,

    pub fn init(initial_count: u32, max_count: u32) !OsSemaphore {
        if (max_count == 0) return error.SemaphoreCreateFailed;
        if (is_windows) {
            const h = win.CreateSemaphoreW(null, @intCast(initial_count), @intCast(max_count), null) orelse return error.SemaphoreCreateFailed;
            return .{ .handle = h };
        } else {
            var s: posix.sem_t = .{};
            if (posix.sem_init(&s, 0, initial_count) != 0) return error.SemaphoreCreateFailed;
            return .{ .handle = s };
        }
    }

    pub fn wait(self: *OsSemaphore) void {
        if (is_windows) {
            _ = win.WaitForSingleObject(self.handle, 0xFFFFFFFF);
        } else {
            _ = posix.sem_wait(&self.handle);
        }
    }

    pub fn post(self: *OsSemaphore) void {
        if (is_windows) {
            _ = win.ReleaseSemaphore(self.handle, 1, null);
        } else {
            _ = posix.sem_post(&self.handle);
        }
    }

    pub fn deinit(self: *OsSemaphore) void {
        if (is_windows) {
            _ = win.CloseHandle(self.handle);
        } else {
            _ = posix.sem_destroy(&self.handle);
        }
    }
};

/// Cross-platform TCP networking primitives & OS signal hooks (Windows Winsock2 & POSIX/Linux Sockets).
pub const NetOs = struct {
    pub fn initSubsystems() !void {
        shutdown_flag.store(false, .seq_cst);
        if (is_windows) {
            var wsaData: win.WSADATA = undefined;
            if (win.WSAStartup(0x0202, &wsaData) != 0) {
                return error.WinsockInitFailed;
            }
            _ = win.SetConsoleCtrlHandler(win.consoleCtrlHandler, 1);
        } else {
            _ = posix.signal(posix.SIGINT, posix.signalHandler);
            _ = posix.signal(posix.SIGTERM, posix.signalHandler);
        }
    }

    pub fn deinitSubsystems() void {
        const sock = master_listener_socket.swap(INVALID_SOCKET, .seq_cst);
        if (sock != INVALID_SOCKET) {
            closeSocket(sock);
        }
        if (is_windows) {
            _ = win.SetConsoleCtrlHandler(win.consoleCtrlHandler, 0);
            _ = win.WSACleanup();
        }
    }

    /// Triggers graceful shutdown across the listener loop and readiness probes.
    pub fn requestShutdown() void {
        shutdown_flag.store(true, .seq_cst);
        const sock = master_listener_socket.swap(INVALID_SOCKET, .seq_cst);
        if (sock != INVALID_SOCKET) {
            if (is_windows) {
                _ = win.closesocket(sock);
            } else {
                _ = posix.shutdown(sock, 2); // SHUT_RDWR wakes blocked accept() on Linux
                _ = posix.close(sock);
            }
        }
    }

    pub fn isShutdownRequested() bool {
        return shutdown_flag.load(.seq_cst);
    }

    pub fn resetShutdownState() void {
        shutdown_flag.store(false, .seq_cst);
    }

    pub fn sleepMs(ms: u32) void {
        if (is_windows) {
            win.Sleep(ms);
        } else {
            _ = posix.usleep(ms * 1000);
        }
    }

    /// Parses an IPv4 string ("0.0.0.0", "127.0.0.1", "localhost", or "a.b.c.d") into network byte order u32.
    pub fn parseIpv4(host: []const u8) u32 {
        if (host.len == 0 or std.mem.eql(u8, host, "0.0.0.0") or std.mem.eql(u8, host, "*")) {
            return 0x00000000; // INADDR_ANY
        }
        if (std.mem.eql(u8, host, "localhost") or std.mem.eql(u8, host, "127.0.0.1")) {
            return @bitCast([4]u8{ 127, 0, 0, 1 });
        }

        var octets: [4]u8 = .{ 127, 0, 0, 1 };
        var it = std.mem.splitScalar(u8, host, '.');
        var idx: usize = 0;
        while (it.next()) |part| : (idx += 1) {
            if (idx >= 4) return @bitCast([4]u8{ 127, 0, 0, 1 });
            octets[idx] = std.fmt.parseInt(u8, part, 10) catch return @bitCast([4]u8{ 127, 0, 0, 1 });
        }
        if (idx != 4) return @bitCast([4]u8{ 127, 0, 0, 1 });
        return @bitCast(octets);
    }

    pub fn createListenerSocket(host: []const u8, port: u16, backlog: i32) !SOCKET {
        const sock: SOCKET = if (is_windows)
            win.socket(2, 1, 6) // AF_INET, SOCK_STREAM, IPPROTO_TCP
        else
            posix.socket(2, 1, 6);

        if (sock == INVALID_SOCKET) return error.SocketCreateFailed;
        errdefer closeSocket(sock);

        // Enable SO_REUSEADDR for fast container / process restarts
        if (is_windows) {
            const reuse: u32 = 1;
            const reuse_bytes: [4]u8 = @bitCast(reuse);
            _ = win.setsockopt(sock, win.SOL_SOCKET, win.SO_REUSEADDR, &reuse_bytes, @sizeOf(u32));
        } else {
            const reuse: c_int = 1;
            _ = posix.setsockopt(sock, posix.SOL_SOCKET, posix.SO_REUSEADDR, &reuse, @sizeOf(c_int));
        }

        var server_addr: sockaddr_in = .{
            .sin_family = 2,
            .sin_port = std.mem.nativeToBig(u16, port),
            .sin_addr = parseIpv4(host),
        };

        if (is_windows) {
            if (win.bind(sock, @ptrCast(&server_addr), @sizeOf(sockaddr_in)) == SOCKET_ERROR) {
                return error.SocketBindFailed;
            }
            if (win.listen(sock, backlog) == SOCKET_ERROR) {
                return error.SocketListenFailed;
            }
        } else {
            if (posix.bind(sock, @ptrCast(&server_addr), @sizeOf(sockaddr_in)) != 0) {
                return error.SocketBindFailed;
            }
            if (posix.listen(sock, backlog) != 0) {
                return error.SocketListenFailed;
            }
        }

        master_listener_socket.store(sock, .seq_cst);
        return sock;
    }

    pub fn acceptClient(server_socket: SOCKET) ?SOCKET {
        if (isShutdownRequested()) return null;
        var client_addr: sockaddr_in = undefined;
        if (is_windows) {
            var addr_len: i32 = @sizeOf(sockaddr_in);
            const client = win.accept(server_socket, @ptrCast(&client_addr), &addr_len);
            return if (client == INVALID_SOCKET) null else client;
        } else {
            var addr_len: u32 = @sizeOf(sockaddr_in);
            const client = posix.accept(server_socket, @ptrCast(&client_addr), &addr_len);
            return if (client < 0) null else client;
        }
    }

    pub fn configureClientSocket(sock: SOCKET, timeout_ms: u32) !void {
        if (is_windows) {
            const timeout_bytes: [4]u8 = @bitCast(timeout_ms);
            if (win.setsockopt(sock, win.SOL_SOCKET, win.SO_RCVTIMEO, &timeout_bytes, @sizeOf(u32)) == SOCKET_ERROR) {
                return error.SocketOptionFailed;
            }
            if (win.setsockopt(sock, win.SOL_SOCKET, win.SO_SNDTIMEO, &timeout_bytes, @sizeOf(u32)) == SOCKET_ERROR) {
                return error.SocketOptionFailed;
            }
        } else {
            const tv: posix.timeval = .{
                .tv_sec = @intCast(timeout_ms / 1000),
                .tv_usec = @intCast((timeout_ms % 1000) * 1000),
            };
            if (posix.setsockopt(sock, posix.SOL_SOCKET, posix.SO_RCVTIMEO, &tv, @sizeOf(posix.timeval)) != 0) {
                return error.SocketOptionFailed;
            }
            if (posix.setsockopt(sock, posix.SOL_SOCKET, posix.SO_SNDTIMEO, &tv, @sizeOf(posix.timeval)) != 0) {
                return error.SocketOptionFailed;
            }
        }
    }

    pub fn recv(sock: SOCKET, buf: []u8) isize {
        if (is_windows) {
            return @intCast(win.recv(sock, buf.ptr, @intCast(buf.len), 0));
        } else {
            return posix.recv(sock, buf.ptr, buf.len, 0);
        }
    }

    pub fn send(sock: SOCKET, data: []const u8) isize {
        if (is_windows) {
            return @intCast(win.send(sock, data.ptr, @intCast(data.len), 0));
        } else {
            return posix.send(sock, data.ptr, data.len, posix.MSG_NOSIGNAL);
        }
    }

    pub fn shutdownAndClose(sock: SOCKET) void {
        if (is_windows) {
            _ = win.shutdown(sock, 1); // SD_SEND
            _ = win.closesocket(sock);
        } else {
            _ = posix.shutdown(sock, 1); // SHUT_WR
            _ = posix.close(sock);
        }
    }

    pub fn closeSocket(sock: SOCKET) void {
        if (is_windows) {
            _ = win.closesocket(sock);
        } else {
            _ = posix.close(sock);
        }
    }
};
