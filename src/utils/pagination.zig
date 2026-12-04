const std = @import("std");
const Request = @import("../server/request.zig").Request;

pub const SortOrder = enum {
    asc,
    desc,

    pub fn fromString(s: []const u8) ?SortOrder {
        if (std.ascii.eqlIgnoreCase(s, "asc")) return .asc;
        if (std.ascii.eqlIgnoreCase(s, "desc")) return .desc;
        return null;
    }
};

pub const PageParams = struct {
    limit: usize = 100,
    offset: usize = 0,
    sort_by: ?[]const u8 = null,
    order: SortOrder = .asc,
    search: ?[]const u8 = null,
    envelope: bool = false,
};

pub const Pagination = struct {
    pub const DEFAULT_LIMIT: usize = 100;
    pub const MAX_LIMIT: usize = 500;

    /// Parses `?limit=`, `?offset=`, `?page=`, `?sort_by=`, `?order=`, `?search=`, and `?envelope=` query parameters.
    pub fn parse(req: *const Request) !PageParams {
        var params: PageParams = .{};

        if (req.getQueryParam("limit")) |lim_str| {
            const parsed = std.fmt.parseInt(usize, lim_str, 10) catch return error.InvalidLimit;
            if (parsed == 0 or parsed > MAX_LIMIT) return error.InvalidLimit;
            params.limit = parsed;
        }

        if (req.getQueryParam("offset")) |off_str| {
            params.offset = std.fmt.parseInt(usize, off_str, 10) catch return error.InvalidOffset;
        } else if (req.getQueryParam("page")) |page_str| {
            const page = std.fmt.parseInt(usize, page_str, 10) catch return error.InvalidPage;
            if (page == 0) return error.InvalidPage;
            params.offset = (page - 1) * params.limit;
        }

        if (req.getQueryParam("sort_by")) |sb| {
            if (sb.len > 0) params.sort_by = sb;
        }

        if (req.getQueryParam("order")) |ord_str| {
            params.order = SortOrder.fromString(ord_str) orelse return error.InvalidSortOrder;
        }

        if (req.getQueryParam("search")) |q| {
            if (q.len > 0) params.search = q;
        }

        if (req.getQueryParam("envelope")) |env_str| {
            params.envelope = std.ascii.eqlIgnoreCase(env_str, "true") or std.mem.eql(u8, env_str, "1");
        }

        return params;
    }

    /// Safely slices a collection by `offset` and `limit` without out-of-bounds panics.
    pub fn slicePage(comptime T: type, items: []const T, params: PageParams) []const T {
        if (params.offset >= items.len) return items[0..0];
        const end = @min(items.len, params.offset + params.limit);
        return items[params.offset..end];
    }

    /// Case-insensitive substring search helper for `?search=` filtering.
    pub fn containsIgnoreCase(haystack: []const u8, needle: []const u8) bool {
        if (needle.len == 0) return true;
        if (needle.len > haystack.len) return false;
        var i: usize = 0;
        while (i + needle.len <= haystack.len) : (i += 1) {
            if (std.ascii.eqlIgnoreCase(haystack[i .. i + needle.len], needle)) {
                return true;
            }
        }
        return false;
    }

    /// Wraps a serialized JSON array `[...]` into a pagination metadata envelope if `params.envelope` is true.
    pub fn formatResponse(
        allocator: std.mem.Allocator,
        json_array: []const u8,
        total_matching: usize,
        params: PageParams,
    ) ![]const u8 {
        if (!params.envelope) {
            return allocator.dupe(u8, json_array);
        }
        const has_more = (params.offset + params.limit) < total_matching;
        return std.fmt.allocPrint(
            allocator,
            "{{\"total\":{d},\"limit\":{d},\"offset\":{d},\"has_more\":{s},\"data\":{s}}}",
            .{
                total_matching,
                params.limit,
                params.offset,
                if (has_more) "true" else "false",
                json_array,
            },
        );
    }
};
