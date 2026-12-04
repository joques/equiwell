const std = @import("std");
const Request = @import("request.zig").Request;
const Response = @import("response.zig").Response;
const JwtManager = @import("../auth/jwt.zig").JwtManager;
const Rbac = @import("../auth/rbac.zig").Rbac;
const UserRole = @import("../models/user.zig").UserRole;
const metrics_mod = @import("../observability/metrics.zig");

/// Endpoint rate-limit classification tier.
pub const RateLimitTier = enum(u8) {
    exempt = 0,
    auth = 1,
    ai = 2,
    general = 3,
};

/// Result of a per-client rate limit check.
pub const RateLimitResult = struct {
    allowed: bool,
    limit: u32,
    remaining: u32,
    retry_after_sec: u32,
};

/// Thread-safe, zero-heap-allocation Per-IP Token Bucket Rate Limiter.
pub const RateLimiter = struct {
    pub const BUCKET_COUNT: usize = 256;
    pub const WINDOW_SECONDS: i64 = 60;

    const Bucket = struct {
        key_hash: u64 = 0,
        window_start_sec: i64 = 0,
        request_count: u32 = 0,
        active: bool = false,
    };

    buckets: [BUCKET_COUNT]Bucket = @splat(.{}),
    lock: std.atomic.Value(bool) = std.atomic.Value(bool).init(false),
    general_limit_per_min: u32 = 300,
    auth_limit_per_min: u32 = 60,
    ai_limit_per_min: u32 = 120,

    pub fn init(general_limit: u32, auth_limit: u32, ai_limit: u32) RateLimiter {
        return .{
            .general_limit_per_min = if (general_limit > 0) general_limit else 300,
            .auth_limit_per_min = if (auth_limit > 0) auth_limit else 60,
            .ai_limit_per_min = if (ai_limit > 0) ai_limit else 120,
        };
    }

    fn lockSpin(self: *RateLimiter) void {
        while (self.lock.cmpxchgWeak(false, true, .acquire, .monotonic) != null) {
            std.atomic.spinLoopHint();
        }
    }

    fn unlockSpin(self: *RateLimiter) void {
        self.lock.store(false, .release);
    }

    /// Classifies an HTTP path into a rate-limiting tier.
    pub fn classifyPath(raw_path: []const u8) RateLimitTier {
        const path = if (std.mem.startsWith(u8, raw_path, "/api/v1/"))
            raw_path[7..]
        else if (std.mem.eql(u8, raw_path, "/api/v1"))
            "/"
        else
            raw_path;

        if (std.mem.eql(u8, path, "/health") or
            std.mem.eql(u8, path, "/health/live") or
            std.mem.eql(u8, path, "/health/ready") or
            std.mem.eql(u8, path, "/metrics") or
            std.mem.startsWith(u8, path, "/metrics/"))
        {
            return .exempt;
        }

        if (std.mem.eql(u8, path, "/users/login") or std.mem.eql(u8, path, "/users/register")) {
            return .auth;
        }

        if (std.mem.startsWith(u8, path, "/ai/") or std.mem.eql(u8, path, "/suggestions/generate")) {
            return .ai;
        }

        return .general;
    }

    /// Extracts the originating client IP from X-Forwarded-For or X-Real-IP headers, falling back to 127.0.0.1.
    pub fn extractClientIp(headers: []const u8) []const u8 {
        var lines = std.mem.splitSequence(u8, headers, "\r\n");
        while (lines.next()) |line| {
            if (line.len > 16 and std.ascii.startsWithIgnoreCase(line[0..16], "x-forwarded-for:")) {
                const raw_val = std.mem.trim(u8, line[16..], " \t");
                if (std.mem.indexOfScalar(u8, raw_val, ',')) |comma_idx| {
                    const first_ip = std.mem.trim(u8, raw_val[0..comma_idx], " \t");
                    if (first_ip.len > 0) return first_ip;
                } else if (raw_val.len > 0) {
                    return raw_val;
                }
            } else if (line.len > 10 and std.ascii.startsWithIgnoreCase(line[0..10], "x-real-ip:")) {
                const raw_val = std.mem.trim(u8, line[10..], " \t");
                if (raw_val.len > 0) return raw_val;
            }
        }
        return "127.0.0.1";
    }

    /// Evaluates and records a request against the client's per-tier quota.
    pub fn check(self: *RateLimiter, client_ip: []const u8, raw_path: []const u8) RateLimitResult {
        const tier = classifyPath(raw_path);
        if (tier == .exempt) {
            return .{ .allowed = true, .limit = 0, .remaining = 0, .retry_after_sec = 0 };
        }

        const limit: u32 = switch (tier) {
            .auth => self.auth_limit_per_min,
            .ai => self.ai_limit_per_min,
            .general => self.general_limit_per_min,
            .exempt => 0,
        };

        // Compute deterministic FNV-1a 64-bit hash over client_ip + tier
        var hash: u64 = 14695981039346656037;
        for (client_ip) |b| {
            hash ^= b;
            hash *%= 1099511628211;
        }
        hash ^= @backingInt(tier);
        hash *%= 1099511628211;

        const now_sec = metrics_mod.getUnixTimestamp();

        self.lockSpin();
        defer self.unlockSpin();

        var target_idx: ?usize = null;
        var empty_idx: ?usize = null;
        var oldest_idx: usize = 0;
        var oldest_time: i64 = std.math.maxInt(i64);

        for (&self.buckets, 0..) |*b, idx| {
            if (b.active and b.key_hash == hash) {
                target_idx = idx;
                break;
            }
            if (!b.active and empty_idx == null) {
                empty_idx = idx;
            }
            if (b.active and b.window_start_sec < oldest_time) {
                oldest_time = b.window_start_sec;
                oldest_idx = idx;
            }
        }

        const slot_idx = target_idx orelse (empty_idx orelse oldest_idx);
        var bucket = &self.buckets[slot_idx];

        if (!bucket.active or bucket.key_hash != hash or (now_sec - bucket.window_start_sec) >= WINDOW_SECONDS or now_sec < bucket.window_start_sec) {
            bucket.key_hash = hash;
            bucket.window_start_sec = now_sec;
            bucket.request_count = 1;
            bucket.active = true;
            return .{
                .allowed = true,
                .limit = limit,
                .remaining = if (limit > 1) limit - 1 else 0,
                .retry_after_sec = @intCast(WINDOW_SECONDS),
            };
        }

        const elapsed = now_sec - bucket.window_start_sec;
        const reset_sec: u32 = if (elapsed < WINDOW_SECONDS) @intCast(WINDOW_SECONDS - elapsed) else 1;

        if (bucket.request_count >= limit) {
            return .{
                .allowed = false,
                .limit = limit,
                .remaining = 0,
                .retry_after_sec = reset_sec,
            };
        }

        bucket.request_count += 1;
        return .{
            .allowed = true,
            .limit = limit,
            .remaining = limit - bucket.request_count,
            .retry_after_sec = reset_sec,
        };
    }
};

/// Middleware execution pipeline.
pub const Middleware = struct {
    jwt_mgr: JwtManager,
    rate_limiter: ?*RateLimiter = null,

    pub fn init(jwt_mgr: JwtManager) Middleware {
        return .{ .jwt_mgr = jwt_mgr, .rate_limiter = null };
    }

    pub fn initWithRateLimiter(jwt_mgr: JwtManager, rate_limiter: *RateLimiter) Middleware {
        return .{ .jwt_mgr = jwt_mgr, .rate_limiter = rate_limiter };
    }

    /// Evaluates rate limit for incoming request if a RateLimiter is attached.
    /// External HTTP headers (such as X-RateLimit-Test-Limit) are strictly ignored to prevent client manipulation.
    pub fn checkRateLimit(self: Middleware, req: *const Request) RateLimitResult {
        if (self.rate_limiter) |limiter| {
            const client_ip = RateLimiter.extractClientIp(req.headers);
            return limiter.check(client_ip, req.path);
        }
        return .{ .allowed = true, .limit = 0, .remaining = 0, .retry_after_sec = 0 };
    }

    /// Authenticates incoming request by parsing Bearer JWT token in Authorization header.
    pub fn authenticate(self: Middleware, req: *Request) void {
        var lines = std.mem.splitSequence(u8, req.headers, "\r\n");
        while (lines.next()) |line| {
            if (std.ascii.startsWithIgnoreCase(line, "authorization:")) {
                const header_val = std.mem.trim(u8, line[14..], " \t");
                if (Rbac.extractBearerToken(header_val)) |token_str| {
                    req.user = self.jwt_mgr.verifyToken(req.allocator, token_str);
                }
                break;
            }
        }
    }

    /// Enforces required authentication.
    pub fn requireAuth(req: *const Request, res: *const Response) !bool {
        if (req.user == null) {
            try res.unauthorized("Authentication token required.");
            return false;
        }
        return true;
    }

    /// Enforces admin role access.
    pub fn requireAdmin(req: *const Request, res: *const Response) !bool {
        if (!try requireAuth(req, res)) return false;
        if (!Rbac.isAdmin(req.user.?)) {
            try res.forbidden("Administrator privileges required.");
            return false;
        }
        return true;
    }

    /// Enforces non-viewer role access.
    pub fn requireNonViewer(req: *const Request, res: *const Response) !bool {
        if (!try requireAuth(req, res)) return false;
        if (!Rbac.isNonViewer(req.user.?)) {
            try res.forbidden("Read-only viewers cannot perform this operation.");
            return false;
        }
        return true;
    }
};
