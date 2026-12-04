const std = @import("std");

/// Cross-Origin Resource Sharing (CORS) and OWASP Security Hardening header provider.
pub const Cors = struct {
    pub const headers =
        "Access-Control-Allow-Origin: *\r\n" ++
        "Access-Control-Allow-Methods: GET, HEAD, POST, PUT, PATCH, DELETE, OPTIONS\r\n" ++
        "Access-Control-Allow-Headers: Content-Type, Authorization, X-Request-ID, X-Correlation-ID\r\n" ++
        "Access-Control-Expose-Headers: X-Request-ID, X-RateLimit-Limit, X-RateLimit-Remaining, X-RateLimit-Reset, Retry-After\r\n" ++
        "X-Content-Type-Options: nosniff\r\n" ++
        "X-Frame-Options: DENY\r\n" ++
        "Strict-Transport-Security: max-age=31536000; includeSubDomains\r\n" ++
        "Referrer-Policy: no-referrer\r\n" ++
        "Content-Security-Policy: default-src 'none'; frame-ancestors 'none'\r\n" ++
        "Cache-Control: no-store\r\n";

    pub fn formatHeaders(allocator: std.mem.Allocator, allowed_origins: []const u8) ![]const u8 {
        return std.fmt.allocPrint(
            allocator,
            "Access-Control-Allow-Origin: {s}\r\n" ++
                "Access-Control-Allow-Methods: GET, HEAD, POST, PUT, PATCH, DELETE, OPTIONS\r\n" ++
                "Access-Control-Allow-Headers: Content-Type, Authorization, X-Request-ID, X-Correlation-ID\r\n" ++
                "Access-Control-Expose-Headers: X-Request-ID, X-RateLimit-Limit, X-RateLimit-Remaining, X-RateLimit-Reset, Retry-After\r\n" ++
                "X-Content-Type-Options: nosniff\r\n" ++
                "X-Frame-Options: DENY\r\n" ++
                "Strict-Transport-Security: max-age=31536000; includeSubDomains\r\n" ++
                "Referrer-Policy: no-referrer\r\n" ++
                "Content-Security-Policy: default-src 'none'; frame-ancestors 'none'\r\n" ++
                "Cache-Control: no-store\r\n",
            .{allowed_origins},
        );
    }
};
