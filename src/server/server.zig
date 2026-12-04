const std = @import("std");
const Config = @import("../config/config.zig").Config;
const Router = @import("router.zig").Router;
const Request = @import("request.zig").Request;
const Response = @import("response.zig").Response;
const Middleware = @import("middleware.zig").Middleware;
const Logger = @import("../observability/logger.zig").Logger;
const Metrics = @import("../observability/metrics.zig").Metrics;
const Tracing = @import("../observability/tracing.zig").Tracing;
const net_os = @import("net_os.zig");
const NetOs = net_os.NetOs;
const OsSemaphore = net_os.OsSemaphore;

/// Centralized hard limit on maximum allowed HTTP request body size (10 MB).
/// Prevents unauthenticated memory exhaustion and Out-Of-Memory (OOM) denial-of-service attacks.
pub const MAX_BODY_SIZE: usize = 10 * 1024 * 1024;

/// Default socket read/write timeout in milliseconds to mitigate Slowloris attacks.
pub const DEFAULT_SOCKET_TIMEOUT_MS: u32 = 5000;

pub const SOCKET = net_os.SOCKET;
pub const INVALID_SOCKET = net_os.INVALID_SOCKET;
pub const SOCKET_ERROR = net_os.SOCKET_ERROR;

/// Atomic spinlock mutex.
pub const SpinMutex = struct {
    state: std.atomic.Value(bool) = std.atomic.Value(bool).init(false),

    pub fn lock(self: *SpinMutex) void {
        while (self.state.cmpxchgWeak(false, true, .acquire, .monotonic) != null) {
            std.atomic.spinLoopHint();
        }
    }

    pub fn unlock(self: *SpinMutex) void {
        self.state.store(false, .release);
    }
};

/// Bounded concurrent worker pool preventing thread exhaustion and thread-bombing (Windows & POSIX).
pub const WorkerPool = struct {
    pub const QUEUE_CAPACITY = 256;

    mutex: SpinMutex = .{},
    sem: OsSemaphore,
    queue: [QUEUE_CAPACITY]SOCKET = undefined,
    head: usize = 0,
    tail: usize = 0,
    count: usize = 0,
    running: std.atomic.Value(bool) = std.atomic.Value(bool).init(true),
    threads: []std.Thread,
    allocator: std.mem.Allocator,

    pub fn init(allocator: std.mem.Allocator, num_workers: usize, server: *Server) !*WorkerPool {
        const pool = try allocator.create(WorkerPool);
        pool.allocator = allocator;
        pool.mutex = .{};
        pool.sem = try OsSemaphore.init(0, QUEUE_CAPACITY);
        pool.head = 0;
        pool.tail = 0;
        pool.count = 0;
        pool.running.store(true, .seq_cst);

        const actual_workers = @max(1, @min(num_workers, 64));
        pool.threads = try allocator.alloc(std.Thread, actual_workers);

        for (pool.threads) |*t| {
            t.* = try std.Thread.spawn(.{}, workerThreadFn, .{ pool, server });
        }
        return pool;
    }

    pub fn post(self: *WorkerPool, sock: SOCKET) bool {
        self.mutex.lock();
        if (self.count >= QUEUE_CAPACITY) {
            self.mutex.unlock();
            return false;
        }

        self.queue[self.tail] = sock;
        self.tail = (self.tail + 1) % QUEUE_CAPACITY;
        self.count += 1;
        self.mutex.unlock();

        self.sem.post();
        return true;
    }

    fn workerThreadFn(self: *WorkerPool, server: *Server) void {
        while (true) {
            self.sem.wait();

            var sock: SOCKET = INVALID_SOCKET;
            self.mutex.lock();
            if (self.count > 0) {
                sock = self.queue[self.head];
                self.head = (self.head + 1) % QUEUE_CAPACITY;
                self.count -= 1;
            }
            const should_stop = !self.running.load(.monotonic) and (self.count == 0) and (sock == INVALID_SOCKET);
            self.mutex.unlock();

            if (sock != INVALID_SOCKET) {
                server.processSocket(sock);
            }
            if (should_stop) break;
        }
    }

    /// Drains all queued and active in-flight connections before joining worker threads.
    pub fn drainAndDeinit(self: *WorkerPool, server: *Server, max_drain_ms: u32) void {
        var elapsed_ms: u32 = 0;
        while (elapsed_ms < max_drain_ms) : (elapsed_ms += 10) {
            self.mutex.lock();
            const queued = self.count;
            self.mutex.unlock();
            const active = server.metrics.active_requests.load(.monotonic);
            if (queued == 0 and active <= 0) break;
            NetOs.sleepMs(10);
        }

        self.running.store(false, .seq_cst);
        for (0..self.threads.len) |_| {
            self.sem.post();
        }
        for (self.threads) |t| {
            t.join();
        }
        self.sem.deinit();
        self.allocator.free(self.threads);
        self.allocator.destroy(self);
    }
};

/// Cross-platform Enterprise TCP Server managing connections, thread execution, and socket IO.
pub const Server = struct {
    config: Config,
    router: *Router,
    middleware: Middleware,
    logger: Logger,
    metrics: *Metrics,
    allocator: std.mem.Allocator,

    pub fn init(
        allocator: std.mem.Allocator,
        config: Config,
        router: *Router,
        middleware: Middleware,
        logger: Logger,
        metrics: *Metrics,
    ) Server {
        return .{
            .allocator = allocator,
            .config = config,
            .router = router,
            .middleware = middleware,
            .logger = logger,
            .metrics = metrics,
        };
    }

    /// Starts the TCP socket listener and enters the accept event loop until a shutdown signal is received.
    pub fn start(self: *Server) !void {
        try NetOs.initSubsystems();
        defer NetOs.deinitSubsystems();

        const server_socket = NetOs.createListenerSocket(self.config.host, self.config.port, 128) catch |err| {
            self.logger.err("Failed to initialize listener socket on {s}:{d} ({})", .{ self.config.host, self.config.port, err });
            return err;
        };

        std.debug.print("\n=======================================================\n", .{});
        std.debug.print("  EquiWell Enterprise Backend (Zig v0.17)\n", .{});
        std.debug.print("  Listening on http://{s}:{d}\n", .{ self.config.host, self.config.port });
        std.debug.print("  API Base: /api/v1 (Canonical) + Legacy Root\n", .{});
        std.debug.print("  Worker Pool: {d} Threads (Bounded Capacity {d})\n", .{ self.config.worker_pool_size, WorkerPool.QUEUE_CAPACITY });
        std.debug.print("  Max Request Body: {d} MB | Socket Timeout: {d}ms\n", .{ self.config.max_body_size / (1024 * 1024), self.config.socket_timeout_ms });
        std.debug.print("  Architecture: Cross-Platform Layered Clean Enterprise\n", .{});
        std.debug.print("=======================================================\n\n", .{});

        // Initialize bounded worker pool
        const pool = try WorkerPool.init(self.allocator, self.config.worker_pool_size, self);
        defer pool.drainAndDeinit(self, 5000);

        while (!NetOs.isShutdownRequested()) {
            const client_socket = NetOs.acceptClient(server_socket) orelse {
                if (NetOs.isShutdownRequested()) break;
                continue;
            };

            // Configure socket timeouts immediately to prevent Slowloris attacks
            NetOs.configureClientSocket(client_socket, self.config.socket_timeout_ms) catch {
                NetOs.shutdownAndClose(client_socket);
                continue;
            };

            // Dispatch to bounded worker pool
            if (!pool.post(client_socket)) {
                // Queue saturated: record metric, apply backpressure and return 503 Service Unavailable
                self.metrics.recordQueueRejection();
                var arena = std.heap.ArenaAllocator.init(self.allocator);
                const req_allocator = arena.allocator();
                const response: Response = .{ .socket = client_socket, .allocator = req_allocator };
                response.serviceUnavailable("Server is under heavy load. Please retry shortly.") catch {};
                arena.deinit();
                NetOs.shutdownAndClose(client_socket);
            }
        }

        std.debug.print("\n[Server] Shutdown signal received. Draining in-flight requests and closing PostgreSQL connection...\n", .{});
    }

    /// Single entrypoint managing connection lifecycle with deterministic cleanup and metric recording.
    pub fn processSocket(self: *Server, client_socket: SOCKET) void {
        const start_time = self.metrics.recordRequestStart();
        var status_code: u16 = 200;
        var bytes_sent: usize = 0;
        var total_req_bytes: usize = 0;
        var is_security_rejection: bool = false;

        self.handleConnection(client_socket, &status_code, &bytes_sent, &total_req_bytes, &is_security_rejection) catch |err| {
            self.logger.err("Error processing client connection: {}", .{err});
            self.metrics.recordWorkerTaskFailed();
        };
        self.metrics.recordRequestComplete(start_time, status_code, total_req_bytes, bytes_sent, is_security_rejection);
        self.metrics.recordWorkerTaskCompleted();

        NetOs.shutdownAndClose(client_socket);
    }

    fn handleConnection(
        self: *Server,
        client_socket: SOCKET,
        status_code: *u16,
        bytes_sent: *usize,
        total_req_bytes: *usize,
        is_security_rejection: *bool,
    ) !void {
        var arena = std.heap.ArenaAllocator.init(self.allocator);
        defer arena.deinit();
        const req_allocator = arena.allocator();

        var buffer: [8192]u8 = undefined;
        var total_read: usize = 0;
        var header_end_pos: ?usize = null;
        var content_length: usize = 0;

        while (total_read < buffer.len) {
            const bytes_recv = NetOs.recv(client_socket, buffer[total_read..]);
            if (bytes_recv <= 0) break;
            total_read += @intCast(bytes_recv);

            if (std.mem.indexOf(u8, buffer[0..total_read], "\r\n\r\n")) |pos| {
                header_end_pos = pos;
                break;
            }
        }
        total_req_bytes.* = total_read;

        if (header_end_pos == null) {
            // Buffer filled to 8KB without finding \r\n\r\n (Oversized headers)
            if (total_read >= buffer.len) {
                is_security_rejection.* = true;
                const response: Response = .{
                    .socket = client_socket,
                    .allocator = req_allocator,
                    .status_code_ptr = status_code,
                    .bytes_sent_ptr = bytes_sent,
                };
                try response.requestHeaderFieldsTooLarge("Request headers exceed maximum size limit of 8192 bytes.");
            }
            return;
        }

        const header_end = header_end_pos.?;
        const raw_headers = buffer[0..header_end];

        // Standards-compliant case-insensitive header scanning and request-smuggling defense
        var cl_count: usize = 0;
        var header_lines = std.mem.splitSequence(u8, raw_headers, "\r\n");
        while (header_lines.next()) |line| {
            if (line.len >= 15 and std.ascii.startsWithIgnoreCase(line[0..15], "content-length:")) {
                const cl_val = std.mem.trim(u8, line[15..], " \t");
                if (cl_val.len == 0) {
                    is_security_rejection.* = true;
                    const response: Response = .{
                        .socket = client_socket,
                        .allocator = req_allocator,
                        .status_code_ptr = status_code,
                        .bytes_sent_ptr = bytes_sent,
                    };
                    return try response.badRequest("Empty Content-Length header.");
                }

                // Strictly validate numeric ASCII decimal characters [0-9]
                for (cl_val) |c| {
                    if (c < '0' or c > '9') {
                        is_security_rejection.* = true;
                        const response: Response = .{
                            .socket = client_socket,
                            .allocator = req_allocator,
                            .status_code_ptr = status_code,
                            .bytes_sent_ptr = bytes_sent,
                        };
                        return try response.badRequest("Invalid Content-Length header format.");
                    }
                }

                const parsed_cl = std.fmt.parseInt(usize, cl_val, 10) catch {
                    is_security_rejection.* = true;
                    const response: Response = .{
                        .socket = client_socket,
                        .allocator = req_allocator,
                        .status_code_ptr = status_code,
                        .bytes_sent_ptr = bytes_sent,
                    };
                    return try response.badRequest("Content-Length exceeds numeric bounds.");
                };

                // Reject conflicting duplicate Content-Length headers (request smuggling mitigation)
                if (cl_count > 0 and parsed_cl != content_length) {
                    is_security_rejection.* = true;
                    const response: Response = .{
                        .socket = client_socket,
                        .allocator = req_allocator,
                        .status_code_ptr = status_code,
                        .bytes_sent_ptr = bytes_sent,
                    };
                    return try response.badRequest("Conflicting duplicate Content-Length headers.");
                }

                content_length = parsed_cl;
                cl_count += 1;
            }
        }

        // Enforce hard upper bound on body size (10MB) before any heap allocation
        if (content_length > self.config.max_body_size) {
            is_security_rejection.* = true;
            const response: Response = .{
                .socket = client_socket,
                .allocator = req_allocator,
                .status_code_ptr = status_code,
                .bytes_sent_ptr = bytes_sent,
            };
            return try response.payloadTooLarge("Request body exceeds maximum allowed size of 10MB.");
        }

        const body_start = header_end + 4;
        var current_body_len = total_read - body_start;

        var body_buf = try req_allocator.alloc(u8, content_length);
        if (current_body_len > 0) {
            const copy_len = @min(current_body_len, content_length);
            @memcpy(body_buf[0..copy_len], buffer[body_start .. body_start + copy_len]);
        }

        while (current_body_len < content_length) {
            const bytes_recv = NetOs.recv(client_socket, body_buf[current_body_len..]);
            if (bytes_recv <= 0) break;
            current_body_len += @intCast(bytes_recv);
            total_req_bytes.* += @intCast(bytes_recv);
        }

        var lines = std.mem.splitSequence(u8, raw_headers, "\r\n");
        const request_line = lines.next() orelse return;
        var req_parts = std.mem.splitScalar(u8, request_line, ' ');
        const method = req_parts.next() orelse return;
        const full_url = req_parts.next() orelse return;

        const path = if (std.mem.indexOf(u8, full_url, "?")) |q| full_url[0..q] else full_url;

        const req_id = try Tracing.resolveRequestId(req_allocator, raw_headers);

        const is_head = std.mem.eql(u8, method, "HEAD");
        const effective_method = if (is_head) "GET" else method;

        var response: Response = .{
            .socket = client_socket,
            .allocator = req_allocator,
            .status_code_ptr = status_code,
            .bytes_sent_ptr = bytes_sent,
            .request_id = req_id,
            .suppress_body = is_head,
        };

        if (std.mem.eql(u8, method, "OPTIONS")) {
            return try response.noContent();
        }

        var request: Request = .{
            .method = effective_method,
            .path = path,
            .raw_path = path,
            .full_url = full_url,
            .headers = raw_headers,
            .body = body_buf,
            .request_id = req_id,
            .allocator = req_allocator,
        };

        // 1. Evaluate Application-Level Per-IP Rate Limiting
        const rl = self.middleware.checkRateLimit(&request);
        response.rate_limit = rl.limit;
        response.rate_remaining = rl.remaining;
        response.rate_reset_sec = rl.retry_after_sec;
        if (!rl.allowed) {
            is_security_rejection.* = true;
            return try response.tooManyRequests(
                "Rate limit exceeded for this endpoint tier. Please retry after the cooldown window.",
                rl.retry_after_sec,
                rl.limit,
            );
        }

        // 2. Execute Middleware Chain (Authentication, Request Context)
        self.middleware.authenticate(&request);

        // 3. Dispatch via Router
        self.router.dispatch(&request, &response) catch |err| {
            if (err == error.DatabaseUnavailable) {
                return try response.serviceUnavailable("Database unavailable: write operation rejected to guarantee durability.");
            }
            return err;
        };
    }
};
