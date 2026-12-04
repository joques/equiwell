const std = @import("std");
const is_windows = @import("builtin").os.tag == .windows;

extern "bcrypt" fn BCryptGenRandom(hAlgorithm: ?*anyopaque, pbBuffer: [*]u8, cbBuffer: u32, dwFlags: u32) callconv(std.builtin.CallingConvention.winapi) i32;
extern "c" fn getrandom(buf: [*]u8, buflen: usize, flags: c_uint) callconv(.c) isize;

fn fillCsprngBytes(buf: []u8) !void {
    if (is_windows) {
        const BCRYPT_USE_SYSTEM_PREFERRED_RNG: u32 = 0x00000002;
        if (BCryptGenRandom(null, buf.ptr, @intCast(buf.len), BCRYPT_USE_SYSTEM_PREFERRED_RNG) == 0) {
            return;
        }
        return error.CsprngFailure;
    } else {
        var filled: usize = 0;
        while (filled < buf.len) {
            const n = getrandom(buf.ptr + filled, buf.len - filled, 0);
            if (n <= 0) return error.CsprngFailure;
            filled += @intCast(n);
        }
    }
}

fn constantTimeEql(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return false;
    var diff: u8 = 0;
    for (a, b) |x, y| {
        diff |= x ^ y;
    }
    return diff == 0;
}

/// Vetted OWASP password hashing using Argon2id (RFC 9106) with unique 128-bit OS CSPRNG salts
/// and constant-time verification.
///
/// Primary storage format (PHC string format):
///   `$argon2id$v=19$m=19456,t=2,p=1$<base64_no_pad_salt>$<base64_no_pad_hash>`
///
/// Transitional verification support is retained ONLY for previously stored PBKDF2-HMAC-SHA256
/// hashes with >= 10,000 iterations (`pbkdf2$<rounds>$<hex_salt>$<hex_dk>`).
/// Ordinary fast SHA-256 password hashes are strictly rejected.
pub const Password = struct {
    pub const ARGON2_PARAMS: std.crypto.pwhash.argon2.Params = std.crypto.pwhash.argon2.Params.owasp_2id; // m=19456 KiB (19 MiB), t=2, p=1
    pub const MIN_PBKDF2_ROUNDS: u32 = 10_000;
    pub const SALT_LEN: usize = 16;
    pub const KEY_LEN: usize = 32;

    /// Computes an OWASP Argon2id PHC hash using a fresh per-user OS CSPRNG 128-bit salt.
    pub fn hash(allocator: std.mem.Allocator, password: []const u8) ![]const u8 {
        var salt: [SALT_LEN]u8 = undefined;
        try fillCsprngBytes(&salt);
        return formatArgon2id(allocator, password, &salt, ARGON2_PARAMS);
    }

    /// Computes a deterministic Argon2id PHC hash with an explicit salt (for reproducible fixtures/tests).
    pub fn hashWithSalt(allocator: std.mem.Allocator, password: []const u8, salt_str: []const u8) ![]const u8 {
        var salt_buf: [SALT_LEN]u8 = @splat(0);
        const copy_len = @min(salt_str.len, SALT_LEN);
        @memcpy(salt_buf[0..copy_len], salt_str[0..copy_len]);
        return formatArgon2id(allocator, password, &salt_buf, ARGON2_PARAMS);
    }

    fn formatArgon2id(
        allocator: std.mem.Allocator,
        password: []const u8,
        salt: []const u8,
        params: std.crypto.pwhash.argon2.Params,
    ) ![]const u8 {
        var dk: [KEY_LEN]u8 = undefined;
        try std.crypto.pwhash.argon2.kdf(
            allocator,
            &dk,
            password,
            salt,
            params,
            .argon2id,
            std.Io.failing,
        );

        var salt_b64_buf: [64]u8 = undefined;
        const salt_b64 = std.base64.standard_no_pad.Encoder.encode(&salt_b64_buf, salt);

        var dk_b64_buf: [64]u8 = undefined;
        const dk_b64 = std.base64.standard_no_pad.Encoder.encode(&dk_b64_buf, &dk);

        return try std.fmt.allocPrint(
            allocator,
            "$argon2id$v=19$m={d},t={d},p={d}${s}${s}",
            .{ params.m, params.t, params.p, salt_b64, dk_b64 },
        );
    }

    /// Verifies a candidate password in constant time against stored Argon2id PHC hashes
    /// (or transitional PBKDF2-HMAC-SHA256 >= 10,000 rounds). Rejects raw/unsalted SHA-256.
    pub fn verify(password: []const u8, stored_hash: []const u8) bool {
        if (std.mem.startsWith(u8, stored_hash, "$argon2id$")) {
            return verifyArgon2id(password, stored_hash);
        }

        if (std.mem.startsWith(u8, stored_hash, "pbkdf2$")) {
            return verifyPbkdf2(password, stored_hash);
        }

        // Ordinary fast SHA-256 and unrecognized formats are strictly rejected.
        return false;
    }

    fn verifyArgon2id(password: []const u8, stored_hash: []const u8) bool {
        // Expected PHC format: $argon2id$v=19$m=<m>,t=<t>,p=<p>$<b64_salt>$<b64_dk>
        var it = std.mem.splitScalar(u8, stored_hash, '$');
        const empty_prefix = it.next() orelse return false;
        if (empty_prefix.len != 0) return false;
        const alg = it.next() orelse return false;
        if (!std.mem.eql(u8, alg, "argon2id")) return false;
        const ver = it.next() orelse return false;
        if (!std.mem.eql(u8, ver, "v=19")) return false;
        const param_str = it.next() orelse return false;
        const salt_b64 = it.next() orelse return false;
        const dk_b64 = it.next() orelse return false;
        if (it.next() != null) return false;

        var m: u32 = 0;
        var t: u32 = 0;
        var p: u24 = 0;
        var p_it = std.mem.splitScalar(u8, param_str, ',');
        while (p_it.next()) |kv| {
            if (std.mem.startsWith(u8, kv, "m=")) {
                m = std.fmt.parseInt(u32, kv[2..], 10) catch return false;
            } else if (std.mem.startsWith(u8, kv, "t=")) {
                t = std.fmt.parseInt(u32, kv[2..], 10) catch return false;
            } else if (std.mem.startsWith(u8, kv, "p=")) {
                p = std.fmt.parseInt(u24, kv[2..], 10) catch return false;
            } else {
                return false;
            }
        }
        // Enforce safe bounds (prevent DoS via malicious m/t and ensure single-thread sync safety)
        if (m < 8192 or m > 131072 or t < 1 or t > 16 or p != 1) return false;

        const salt_len = std.base64.standard_no_pad.Decoder.calcSizeForSlice(salt_b64) catch return false;
        if (salt_len < 8 or salt_len > 64) return false;
        var salt_buf: [64]u8 = undefined;
        std.base64.standard_no_pad.Decoder.decode(salt_buf[0..salt_len], salt_b64) catch return false;

        const dk_len = std.base64.standard_no_pad.Decoder.calcSizeForSlice(dk_b64) catch return false;
        if (dk_len < 16 or dk_len > 64) return false;
        var expected_dk: [64]u8 = undefined;
        std.base64.standard_no_pad.Decoder.decode(expected_dk[0..dk_len], dk_b64) catch return false;

        var actual_dk: [64]u8 = undefined;
        const params: std.crypto.pwhash.argon2.Params = .{ .m = m, .t = t, .p = p };
        std.crypto.pwhash.argon2.kdf(
            std.heap.page_allocator,
            actual_dk[0..dk_len],
            password,
            salt_buf[0..salt_len],
            params,
            .argon2id,
            std.Io.failing,
        ) catch return false;

        return constantTimeEql(actual_dk[0..dk_len], expected_dk[0..dk_len]);
    }

    fn verifyPbkdf2(password: []const u8, stored_hash: []const u8) bool {
        var it = std.mem.splitScalar(u8, stored_hash, '$');
        _ = it.next(); // "pbkdf2"
        const rounds_str = it.next() orelse return false;
        const rounds = std.fmt.parseInt(u32, rounds_str, 10) catch return false;
        if (rounds < MIN_PBKDF2_ROUNDS or rounds > 2_000_000) return false;
        const salt_hex = it.next() orelse return false;
        const expected_dk_hex = it.next() orelse return false;
        if (it.next() != null) return false;

        var salt: [SALT_LEN]u8 = undefined;
        _ = std.fmt.hexToBytes(&salt, salt_hex) catch return false;

        var dk: [KEY_LEN]u8 = undefined;
        std.crypto.pwhash.pbkdf2(&dk, password, &salt, rounds, std.crypto.auth.hmac.sha2.HmacSha256) catch return false;
        const actual_dk_hex = std.fmt.bytesToHex(dk, .lower);

        return constantTimeEql(&actual_dk_hex, expected_dk_hex);
    }
};
