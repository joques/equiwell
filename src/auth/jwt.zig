const std = @import("std");
const UserRole = @import("../models/user.zig").UserRole;
const metrics_mod = @import("../observability/metrics.zig");

/// Decoded JWT payload containing the user's identity and assigned RBAC role.
pub const TokenPayload = struct {
    sub: []const u8,
    name: []const u8,
    email: []const u8,
    role: UserRole,
    iat: u64,
    exp: u64,
    _decoded_buf: ?[]const u8 = null,

    pub fn deinit(self: *TokenPayload, allocator: std.mem.Allocator) void {
        if (self._decoded_buf) |buf| {
            allocator.free(buf);
            self._decoded_buf = null;
        }
    }
};

fn constantTimeEql(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return false;
    var diff: u8 = 0;
    for (a, b) |x, y| {
        diff |= x ^ y;
    }
    return diff == 0;
}

fn appendJsonEscaped(allocator: std.mem.Allocator, list: *std.ArrayList(u8), input: []const u8) !void {
    for (input) |c| {
        switch (c) {
            '"' => try list.appendSlice(allocator, "\\\""),
            '\\' => try list.appendSlice(allocator, "\\\\"),
            '\n' => try list.appendSlice(allocator, "\\n"),
            '\r' => try list.appendSlice(allocator, "\\r"),
            '\t' => try list.appendSlice(allocator, "\\t"),
            else => {
                if (c < 0x20) {
                    var esc: [6]u8 = undefined;
                    const s = std.fmt.bufPrint(&esc, "\\u{x:0>4}", .{c}) catch continue;
                    try list.appendSlice(allocator, s);
                } else {
                    try list.append(allocator, c);
                }
            },
        }
    }
}

/// RFC-7519 JSON Web Token manager with HMAC-SHA256 signing, real wall-clock expiration,
/// safe JSON serialization/parsing, and constant-time signature verification.
pub const JwtManager = struct {
    secret: []const u8,
    expiry_seconds: u64 = 3600,

    pub fn init(secret: []const u8, expiry_seconds: u64) JwtManager {
        return .{
            .secret = secret,
            .expiry_seconds = expiry_seconds,
        };
    }

    fn currentUnixTime() u64 {
        const ts = metrics_mod.getUnixTimestamp();
        return if (ts > 0) @intCast(ts) else 1787140000;
    }

    /// Generates a signed JWT string using HMAC-SHA256 with escaped JSON claims and real expiration.
    pub fn generateToken(self: JwtManager, allocator: std.mem.Allocator, user_id: []const u8, name: []const u8, email: []const u8, role: UserRole) ![]const u8 {
        const header_json = "{\"alg\":\"HS256\",\"typ\":\"JWT\"}";

        var header_b64: [64]u8 = undefined;
        const header_slice = std.base64.url_safe_no_pad.Encoder.encode(&header_b64, header_json);

        const now: u64 = currentUnixTime();
        const exp: u64 = now + self.expiry_seconds;
        const role_str = role.toString();

        var payload_buf: std.ArrayList(u8) = .empty;
        defer payload_buf.deinit(allocator);
        try payload_buf.appendSlice(allocator, "{\"sub\":\"");
        try appendJsonEscaped(allocator, &payload_buf, user_id);
        try payload_buf.appendSlice(allocator, "\",\"name\":\"");
        try appendJsonEscaped(allocator, &payload_buf, name);
        try payload_buf.appendSlice(allocator, "\",\"email\":\"");
        try appendJsonEscaped(allocator, &payload_buf, email);
        try payload_buf.appendSlice(allocator, "\",\"role\":\"");
        try appendJsonEscaped(allocator, &payload_buf, role_str);
        const tail = try std.fmt.allocPrint(allocator, "\",\"iat\":{d},\"exp\":{d}}}", .{ now, exp });
        defer allocator.free(tail);
        try payload_buf.appendSlice(allocator, tail);

        const payload_json = payload_buf.items;

        const payload_b64_len = std.base64.url_safe_no_pad.Encoder.calcSize(payload_json.len);
        const payload_b64 = try allocator.alloc(u8, payload_b64_len);
        defer allocator.free(payload_b64);
        _ = std.base64.url_safe_no_pad.Encoder.encode(payload_b64, payload_json);

        const signing_input = try std.fmt.allocPrint(allocator, "{s}.{s}", .{ header_slice, payload_b64 });
        defer allocator.free(signing_input);

        var hmac_out: [32]u8 = undefined;
        std.crypto.auth.hmac.sha2.HmacSha256.create(&hmac_out, signing_input, self.secret);

        var sig_b64: [64]u8 = undefined;
        const sig_slice = std.base64.url_safe_no_pad.Encoder.encode(&sig_b64, &hmac_out);

        return try std.fmt.allocPrint(allocator, "{s}.{s}.{s}", .{ header_slice, payload_b64, sig_slice });
    }

    /// Verifies strict 3-part JWT structure, HS256 header algorithm, constant-time HMAC-SHA256
    /// signature, real JSON payload claims, and wall-clock `exp` expiration.
    pub fn verifyToken(self: JwtManager, allocator: std.mem.Allocator, token: []const u8) ?TokenPayload {
        var it = std.mem.splitScalar(u8, token, '.');
        const header_b64 = it.next() orelse return null;
        const payload_b64 = it.next() orelse return null;
        const sig_b64 = it.next() orelse return null;
        // Reject tokens with extra dot segments
        if (it.next() != null) return null;
        if (header_b64.len == 0 or payload_b64.len == 0 or sig_b64.len == 0) return null;

        // 1. Validate JWT header algorithm is strictly HS256 (blocks alg:none & algorithm confusion)
        const hdr_calc_len = std.base64.url_safe_no_pad.Decoder.calcSizeForSlice(header_b64) catch return null;
        const hdr_decoded = allocator.alloc(u8, hdr_calc_len) catch return null;
        defer allocator.free(hdr_decoded);
        std.base64.url_safe_no_pad.Decoder.decode(hdr_decoded, header_b64) catch return null;

        const parsed_hdr = std.json.parseFromSlice(struct {
            alg: []const u8,
            typ: ?[]const u8 = null,
        }, allocator, hdr_decoded, .{ .allocate = .alloc_always, .ignore_unknown_fields = true }) catch return null;
        defer parsed_hdr.deinit();
        if (!std.mem.eql(u8, parsed_hdr.value.alg, "HS256")) return null;

        // 2. Compute and verify HMAC-SHA256 signature in constant time
        const signing_input = std.fmt.allocPrint(allocator, "{s}.{s}", .{ header_b64, payload_b64 }) catch return null;
        defer allocator.free(signing_input);

        var hmac_out: [32]u8 = undefined;
        std.crypto.auth.hmac.sha2.HmacSha256.create(&hmac_out, signing_input, self.secret);

        var expected_sig: [64]u8 = undefined;
        const sig_slice = std.base64.url_safe_no_pad.Encoder.encode(&expected_sig, &hmac_out);

        if (!constantTimeEql(sig_b64, sig_slice)) {
            return null;
        }

        // 3. Decode and structurally parse payload JSON (eliminates substring/claim-injection attacks)
        const pay_calc_len = std.base64.url_safe_no_pad.Decoder.calcSizeForSlice(payload_b64) catch return null;
        const pay_decoded = allocator.alloc(u8, pay_calc_len) catch return null;
        defer allocator.free(pay_decoded);
        std.base64.url_safe_no_pad.Decoder.decode(pay_decoded, payload_b64) catch return null;

        const parsed = std.json.parseFromSlice(struct {
            sub: []const u8,
            name: []const u8,
            email: []const u8,
            role: []const u8,
            iat: u64,
            exp: u64,
        }, allocator, pay_decoded, .{ .allocate = .alloc_always, .ignore_unknown_fields = true }) catch return null;
        defer parsed.deinit();

        // 4. Enforce token expiration against wall-clock Unix time
        const now = currentUnixTime();
        if (parsed.value.exp <= now) {
            return null;
        }

        const role = UserRole.fromString(parsed.value.role) orelse return null;

        // 5. Pack owned strings into a single contiguous buffer so `deinit()` frees cleanly
        const total_len = parsed.value.sub.len + parsed.value.name.len + parsed.value.email.len;
        const packed_buf = allocator.alloc(u8, total_len) catch return null;
        var offset: usize = 0;

        @memcpy(packed_buf[offset .. offset + parsed.value.sub.len], parsed.value.sub);
        const sub = packed_buf[offset .. offset + parsed.value.sub.len];
        offset += parsed.value.sub.len;

        @memcpy(packed_buf[offset .. offset + parsed.value.name.len], parsed.value.name);
        const name = packed_buf[offset .. offset + parsed.value.name.len];
        offset += parsed.value.name.len;

        @memcpy(packed_buf[offset .. offset + parsed.value.email.len], parsed.value.email);
        const email = packed_buf[offset .. offset + parsed.value.email.len];

        return TokenPayload{
            .sub = sub,
            .name = name,
            .email = email,
            .role = role,
            .iat = parsed.value.iat,
            .exp = parsed.value.exp,
            ._decoded_buf = packed_buf,
        };
    }
};

// Global default JWT instance for backward-compatible package imports
pub const default_jwt = JwtManager.init("equiwell-secret-key-kunene-2026-secure-token", 3600);

pub fn generateToken(allocator: std.mem.Allocator, user_id: []const u8, name: []const u8, email: []const u8, role: UserRole) ![]const u8 {
    return default_jwt.generateToken(allocator, user_id, name, email, role);
}

pub fn verifyToken(allocator: std.mem.Allocator, token: []const u8) ?TokenPayload {
    return default_jwt.verifyToken(allocator, token);
}
