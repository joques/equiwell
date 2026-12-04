const std = @import("std");

pub const app = @import("app/application.zig");
pub const config = @import("config/config.zig");
pub const errors = @import("errors/api_error.zig");
pub const observability = struct {
    pub const logger = @import("observability/logger.zig");
    pub const metrics = @import("observability/metrics.zig");
    pub const tracing = @import("observability/tracing.zig");
};

pub const models = struct {
    pub const user = @import("models/user.zig");
    pub const borehole = @import("models/borehole.zig");
    pub const health = @import("models/health.zig");
    pub const telemetry = @import("models/telemetry.zig");
    pub const allocation = @import("models/allocation.zig");
    pub const logistics = @import("models/logistics.zig");
    pub const community = @import("models/community.zig");
    pub const ai = @import("models/ai.zig");
};

pub const domain = struct {
    pub const hydrogeology = struct {
        pub const factors = @import("domain/hydrogeology/factors.zig");
        pub const mcda = @import("domain/hydrogeology/mcda.zig");
        pub const yield_prediction = @import("domain/hydrogeology/yield_prediction.zig");
        pub const depletion = @import("domain/hydrogeology/depletion.zig");
    };
    pub const equity = struct {
        pub const gini = @import("domain/equity/gini.zig");
        pub const water_stress = @import("domain/equity/water_stress.zig");
    };
    pub const terrain = struct {
        pub const feasibility = @import("domain/terrain/feasibility.zig");
    };
};

pub const auth = struct {
    pub const password = @import("auth/password.zig");
    pub const jwt = @import("auth/jwt.zig");
    pub const permissions = @import("auth/permissions.zig");
    pub const rbac = @import("auth/rbac.zig");
};

pub const database = @import("database/database.zig");

pub const repositories = struct {
    pub const user_repo = @import("repositories/user_repository.zig");
    pub const borehole_repo = @import("repositories/borehole_repository.zig");
    pub const lab_repo = @import("repositories/lab_repository.zig");
    pub const telemetry_repo = @import("repositories/telemetry_repository.zig");
    pub const allocation_repo = @import("repositories/allocation_repository.zig");
    pub const community_repo = @import("repositories/community_repository.zig");
};

pub const services = struct {
    pub const user_service = @import("services/user_service.zig");
    pub const borehole_service = @import("services/borehole_service.zig");
    pub const health_service = @import("services/health_service.zig");
    pub const telemetry_service = @import("services/telemetry_service.zig");
    pub const maintenance_service = @import("services/maintenance_service.zig");
    pub const allocation_service = @import("services/allocation_service.zig");
    pub const community_service = @import("services/community_service.zig");
    pub const logistics_service = @import("services/logistics_service.zig");
    pub const ai_service = @import("services/ai_service.zig");
};

pub const integrations = struct {
    pub const google_maps = @import("integrations/google_maps.zig");
    pub const ai_worker = @import("integrations/ai_worker.zig");
    pub const iot = @import("integrations/iot.zig");
};

pub const server = struct {
    pub const net_os = @import("server/net_os.zig");
    pub const server = @import("server/server.zig");
    pub const router = @import("server/router.zig");
    pub const request = @import("server/request.zig");
    pub const response = @import("server/response.zig");
    pub const middleware = @import("server/middleware.zig");
    pub const cors = @import("server/cors.zig");
};

pub const utils = struct {
    pub const validation = @import("utils/validation.zig");
    pub const ids = @import("utils/ids.zig");
    pub const datetime = @import("utils/datetime.zig");
    pub const json = @import("utils/json.zig");
    pub const pagination = @import("utils/pagination.zig");
};

// =========================================================================
// UNIT TESTS
// =========================================================================

test "JWT generation and verification" {
    const allocator = std.testing.allocator;

    const token = try auth.jwt.generateToken(
        allocator,
        "USR-001",
        "Reinhold Ndevahoma",
        "rndevahoma@equiwell.nam",
        .admin,
    );
    defer allocator.free(token);

    try std.testing.expect(token.len > 0);

    var payload = auth.jwt.verifyToken(allocator, token);
    try std.testing.expect(payload != null);
    if (payload) |*p| {
        defer p.deinit(allocator);
        try std.testing.expectEqualStrings("USR-001", p.sub);
        try std.testing.expectEqualStrings("Reinhold Ndevahoma", p.name);
        try std.testing.expectEqualStrings("rndevahoma@equiwell.nam", p.email);
        try std.testing.expectEqual(models.user.UserRole.admin, p.role);
    }
}

test "Password Argon2id (OWASP) hashing, per-user CSPRNG salt, and SHA-256 rejection" {
    const allocator = std.testing.allocator;
    const pwd = "SecurePassword123!";

    const h1 = try auth.password.Password.hash(allocator, pwd);
    defer allocator.free(h1);
    const h2 = try auth.password.Password.hash(allocator, pwd);
    defer allocator.free(h2);

    try std.testing.expect(std.mem.startsWith(u8, h1, "$argon2id$v=19$m=19456,t=2,p=1$"));
    try std.testing.expect(!std.mem.eql(u8, h1, h2));
    try std.testing.expect(auth.password.Password.verify(pwd, h1));
    try std.testing.expect(auth.password.Password.verify(pwd, h2));
    try std.testing.expect(!auth.password.Password.verify("WrongPassword", h1));

    // Ordinary fast SHA-256 hash MUST be strictly rejected
    const raw_sha256 = "b926e929192ee30e047ab90fc9d1e0d811a4ccc5f0411da2047abfccc8cd8f60";
    try std.testing.expect(!auth.password.Password.verify(pwd, raw_sha256));
}

test "Gini Coefficient Calculation" {
    const values = [_]f64{ 1.0, 2.0, 3.0, 4.0, 5.0 };
    const gini = domain.equity.gini.Gini.computeGini(&values);
    try std.testing.expect(gini > 0.0 and gini < 1.0);
}

test "MCDA Groundwater Suitability Calculation" {
    const suitability = domain.hydrogeology.mcda.Mcda.calculateSuitability(0.9, 0.8, 0.7, 0.85);
    const confidence = domain.hydrogeology.mcda.Mcda.computeConfidenceScore(suitability);
    try std.testing.expect(confidence > 70);
}

test "Input Validation helper functions" {
    const Val = utils.validation.Validation;

    // Coordinate validation & finite floats
    try std.testing.expect(Val.isValidCoordinates(-18.0583, 13.8402));
    try std.testing.expect(!Val.isValidCoordinates(-95.0, 13.0));
    try std.testing.expect(!Val.isValidCoordinates(18.0, 185.0));
    try std.testing.expect(!Val.isValidCoordinates(std.math.nan(f64), 13.0));
    try std.testing.expect(!Val.isValidCoordinates(18.0, std.math.inf(f64)));

    // Email validation
    try std.testing.expect(Val.isValidEmail("rndevahoma@equiwell.nam"));
    try std.testing.expect(!Val.isValidEmail("invalid-email"));
    try std.testing.expect(!Val.isValidEmail("user@.com"));
    try std.testing.expect(!Val.isValidEmail("user@domain..com"));
    try std.testing.expect(!Val.isValidEmail("user name@domain.com"));

    // Password validation
    try std.testing.expect(Val.isValidPassword("SecurePassword123!"));
    try std.testing.expect(!Val.isValidPassword("short"));
    const long_pwd: [129]u8 = @splat('a');
    try std.testing.expect(!Val.isValidPassword(&long_pwd));

    // Date validation (calendar integrity & leap year rules)
    try std.testing.expect(Val.isValidDate("2026-08-19"));
    try std.testing.expect(Val.isValidDate("2024-02-29")); // Valid leap year
    try std.testing.expect(Val.isValidDate("2026-02-28")); // Valid common year Feb
    try std.testing.expect(Val.isValidDate("2026-04-30")); // Valid April 30
    try std.testing.expect(Val.isValidDate("2026-12-31")); // Valid Dec 31
    try std.testing.expect(!Val.isValidDate("2026-02-29")); // Invalid: 2026 not leap
    try std.testing.expect(!Val.isValidDate("2025-02-29")); // Invalid: 2025 not leap
    try std.testing.expect(!Val.isValidDate("2026-04-31")); // Invalid: April has 30 days
    try std.testing.expect(!Val.isValidDate("2026-06-31")); // Invalid: June has 30 days
    try std.testing.expect(!Val.isValidDate("2026-09-31")); // Invalid: September has 30 days
    try std.testing.expect(!Val.isValidDate("2026-11-31")); // Invalid: November has 30 days
    try std.testing.expect(!Val.isValidDate("2026-00-15")); // Invalid: month 00
    try std.testing.expect(!Val.isValidDate("2026-13-19")); // Invalid: month 13
    try std.testing.expect(!Val.isValidDate("2026-05-00")); // Invalid: day 00
    try std.testing.expect(!Val.isValidDate("2026-08-32")); // Invalid: day 32
    try std.testing.expect(!Val.isValidDate("invalid-date"));

    // Percentage & Positive float bounds
    try std.testing.expect(Val.isValidPercentage(100));
    try std.testing.expect(!Val.isValidPercentage(101));
    try std.testing.expect(Val.isValidPositiveFloat(50.5, 1000.0));
    try std.testing.expect(!Val.isValidPositiveFloat(-1.0, 1000.0));
    try std.testing.expect(!Val.isValidPositiveFloat(1001.0, 1000.0));

    // Urgency validation
    try std.testing.expect(Val.isValidUrgency("critical"));
    try std.testing.expect(!Val.isValidUrgency("apocalyptic"));
}

test "Metrics initialization and request recording" {
    var m = observability.metrics.Metrics.init();

    // Start request
    const t0 = m.recordRequestStart();
    try std.testing.expectEqual(@as(u64, 1), m.total_requests.load(.monotonic));
    try std.testing.expectEqual(@as(i64, 1), m.active_requests.load(.monotonic));
    try std.testing.expectEqual(@as(u64, 1), m.peak_active_requests.load(.monotonic));

    // Complete 200 OK
    m.recordRequestComplete(t0, 200, 128, 512, false);
    try std.testing.expectEqual(@as(i64, 0), m.active_requests.load(.monotonic));
    try std.testing.expectEqual(@as(u64, 1), m.successful_requests.load(.monotonic));
    try std.testing.expectEqual(@as(u64, 128), m.total_request_bytes.load(.monotonic));
    try std.testing.expectEqual(@as(u64, 512), m.total_response_bytes.load(.monotonic));

    // Record 400 Bad Request
    const t1 = m.recordRequestStart();
    m.recordRequestComplete(t1, 400, 50, 80, false);
    try std.testing.expectEqual(@as(u64, 1), m.validation_failures.load(.monotonic));
    try std.testing.expectEqual(@as(u64, 1), m.client_error_requests.load(.monotonic));

    // Record 401 Unauthorized
    const t2 = m.recordRequestStart();
    m.recordRequestComplete(t2, 401, 50, 80, false);
    try std.testing.expectEqual(@as(u64, 1), m.authentication_failures.load(.monotonic));

    // Record 403 Forbidden
    const t3 = m.recordRequestStart();
    m.recordRequestComplete(t3, 403, 50, 80, false);
    try std.testing.expectEqual(@as(u64, 1), m.authorization_denials.load(.monotonic));

    // Record 413 Payload Too Large (Security Rejection)
    const t4 = m.recordRequestStart();
    m.recordRequestComplete(t4, 413, 100, 100, true);
    try std.testing.expectEqual(@as(u64, 1), m.rate_or_security_rejections.load(.monotonic));

    // Record 500 Internal Error
    const t5 = m.recordRequestStart();
    m.recordRequestComplete(t5, 500, 50, 80, false);
    try std.testing.expectEqual(@as(u64, 1), m.server_error_requests.load(.monotonic));

    // Queue rejection
    m.recordQueueRejection();
    try std.testing.expectEqual(@as(u64, 1), m.queue_rejections.load(.monotonic));

    // Task completions
    m.recordWorkerTaskCompleted();
    m.recordWorkerTaskFailed();
    try std.testing.expectEqual(@as(u64, 1), m.worker_tasks_completed.load(.monotonic));
    try std.testing.expectEqual(@as(u64, 1), m.worker_tasks_failed.load(.monotonic));
}

test "Metrics JSON serialization and secret isolation" {
    const allocator = std.testing.allocator;
    var m = observability.metrics.Metrics.init();

    const t0 = m.recordRequestStart();
    m.recordRequestComplete(t0, 200, 100, 200, false);

    const json = try m.formatJson(allocator);
    defer allocator.free(json);

    try std.testing.expect(json.len > 0);
    try std.testing.expect(std.mem.indexOf(u8, json, "\"total_requests\":1") != null);
    try std.testing.expect(std.mem.indexOf(u8, json, "\"successful_requests\":1") != null);
    try std.testing.expect(std.mem.indexOf(u8, json, "\"uptime_seconds\":") != null);
    try std.testing.expect(std.mem.indexOf(u8, json, "\"average_latency_ms\":") != null);

    // Verify ZERO sensitive keys are leaked
    try std.testing.expect(std.mem.indexOf(u8, json, "password") == null);
    try std.testing.expect(std.mem.indexOf(u8, json, "secret") == null);
    try std.testing.expect(std.mem.indexOf(u8, json, "token") == null);
    try std.testing.expect(std.mem.indexOf(u8, json, "Authorization") == null);
}

test "NetOs IPv4 parsing and graceful shutdown state" {
    const NetOs = server.net_os.NetOs;
    try std.testing.expectEqual(@as(u32, 0x00000000), NetOs.parseIpv4("0.0.0.0"));
    try std.testing.expectEqual(@as(u32, @bitCast([4]u8{ 127, 0, 0, 1 })), NetOs.parseIpv4("127.0.0.1"));
    try std.testing.expectEqual(@as(u32, @bitCast([4]u8{ 127, 0, 0, 1 })), NetOs.parseIpv4("localhost"));
    try std.testing.expectEqual(@as(u32, @bitCast([4]u8{ 10, 0, 1, 25 })), NetOs.parseIpv4("10.0.1.25"));

    NetOs.resetShutdownState();
    try std.testing.expect(!NetOs.isShutdownRequested());
    NetOs.requestShutdown();
    try std.testing.expect(NetOs.isShutdownRequested());
    NetOs.resetShutdownState();
    try std.testing.expect(!NetOs.isShutdownRequested());
}

test "RateLimiter per-IP token bucket and X-Forwarded-For extraction" {
    const RateLimiter = server.middleware.RateLimiter;
    const RateLimitTier = server.middleware.RateLimitTier;

    // 1. Verify path tier classification
    try std.testing.expectEqual(RateLimitTier.exempt, RateLimiter.classifyPath("/health/ready"));
    try std.testing.expectEqual(RateLimitTier.exempt, RateLimiter.classifyPath("/api/v1/metrics"));
    try std.testing.expectEqual(RateLimitTier.auth, RateLimiter.classifyPath("/api/v1/users/login"));
    try std.testing.expectEqual(RateLimitTier.ai, RateLimiter.classifyPath("/api/v1/ai/predict-yield"));
    try std.testing.expectEqual(RateLimitTier.general, RateLimiter.classifyPath("/api/v1/boreholes"));

    // 2. Verify X-Forwarded-For and X-Real-IP extraction
    try std.testing.expectEqualStrings(
        "196.216.45.12",
        RateLimiter.extractClientIp("Host: localhost\r\nX-Forwarded-For: 196.216.45.12, 10.0.0.1\r\n"),
    );
    try std.testing.expectEqualStrings(
        "41.182.10.5",
        RateLimiter.extractClientIp("Host: localhost\r\nX-Real-IP: 41.182.10.5\r\n"),
    );
    try std.testing.expectEqualStrings(
        "127.0.0.1",
        RateLimiter.extractClientIp("Host: localhost\r\n"),
    );

    // 3. Verify token bucket enforcement (auth limit = 2/min)
    var limiter = RateLimiter.init(10, 2, 5);
    const r1 = limiter.check("196.216.45.12", "/api/v1/users/login");
    try std.testing.expect(r1.allowed);
    try std.testing.expectEqual(@as(u32, 2), r1.limit);
    try std.testing.expectEqual(@as(u32, 1), r1.remaining);

    const r2 = limiter.check("196.216.45.12", "/api/v1/users/login");
    try std.testing.expect(r2.allowed);
    try std.testing.expectEqual(@as(u32, 0), r2.remaining);

    // 3rd request within window must be throttled (allowed = false)
    const r3 = limiter.check("196.216.45.12", "/api/v1/users/login");
    try std.testing.expect(!r3.allowed);
    try std.testing.expectEqual(@as(u32, 0), r3.remaining);
    try std.testing.expect(r3.retry_after_sec > 0);

    // Different IP or different tier is unaffected
    const r_other_ip = limiter.check("196.216.45.99", "/api/v1/users/login");
    try std.testing.expect(r_other_ip.allowed);

    const r_general = limiter.check("196.216.45.12", "/api/v1/boreholes");
    try std.testing.expect(r_general.allowed);
}

test "Pagination query parsing, slicing, and envelope formatting" {
    const allocator = std.testing.allocator;
    const Pagination = utils.pagination.Pagination;
    const Request = server.request.Request;

    const req: Request = .{
        .method = "GET",
        .path = "/api/v1/boreholes",
        .raw_path = "/api/v1/boreholes",
        .full_url = "/api/v1/boreholes?limit=2&page=2&sort_by=yield_lph&order=desc&search=opuwo&envelope=true",
        .headers = "",
        .body = "",
        .allocator = allocator,
    };

    const params = try Pagination.parse(&req);
    try std.testing.expectEqual(@as(usize, 2), params.limit);
    try std.testing.expectEqual(@as(usize, 2), params.offset);
    try std.testing.expectEqualStrings("yield_lph", params.sort_by.?);
    try std.testing.expectEqual(utils.pagination.SortOrder.desc, params.order);
    try std.testing.expectEqualStrings("opuwo", params.search.?);
    try std.testing.expect(params.envelope);

    const nums = [_]u32{ 10, 20, 30, 40, 50 };
    const page_slice = Pagination.slicePage(u32, &nums, params);
    try std.testing.expectEqual(@as(usize, 2), page_slice.len);
    try std.testing.expectEqual(@as(u32, 30), page_slice[0]);
    try std.testing.expectEqual(@as(u32, 40), page_slice[1]);

    try std.testing.expect(Pagination.containsIgnoreCase("Opuwo Central Solar 1", "OPUWO"));
    try std.testing.expect(!Pagination.containsIgnoreCase("Khorixas East", "OPUWO"));

    const env_json = try Pagination.formatResponse(allocator, "[{\"id\":\"BH-1001\"}]", 5, params);
    defer allocator.free(env_json);
    try std.testing.expect(std.mem.indexOf(u8, env_json, "\"total\":5") != null);
    try std.testing.expect(std.mem.indexOf(u8, env_json, "\"has_more\":true") != null);
}

test "Request correlation ID resolution and OWASP security headers" {
    const allocator = std.testing.allocator;
    const Tracing = observability.tracing.Tracing;
    const Cors = server.cors.Cors;

    // 1. Propagate valid client X-Request-ID
    const id1 = try Tracing.resolveRequestId(allocator, "Host: localhost\r\nX-Request-ID: trace-abc-123\r\n");
    defer allocator.free(id1);
    try std.testing.expectEqualStrings("trace-abc-123", id1);

    // 2. Reject unsafe X-Request-ID containing spaces or injection characters and generate a fresh eqw-* ID
    const id2 = try Tracing.resolveRequestId(allocator, "Host: localhost\r\nX-Request-ID: bad id with spaces!\r\n");
    defer allocator.free(id2);
    try std.testing.expect(std.mem.startsWith(u8, id2, "eqw-"));

    // 3. Verify OWASP security headers are present in Cors.headers
    try std.testing.expect(std.mem.indexOf(u8, Cors.headers, "X-Content-Type-Options: nosniff") != null);
    try std.testing.expect(std.mem.indexOf(u8, Cors.headers, "X-Frame-Options: DENY") != null);
    try std.testing.expect(std.mem.indexOf(u8, Cors.headers, "Strict-Transport-Security: max-age=31536000; includeSubDomains") != null);
    try std.testing.expect(std.mem.indexOf(u8, Cors.headers, "Content-Security-Policy:") != null);
}

test "Prometheus / OpenMetrics text exposition format" {
    const allocator = std.testing.allocator;
    var m = observability.metrics.Metrics.init();

    const t0 = m.recordRequestStart();
    m.recordRequestComplete(t0, 200, 128, 512, false);

    const prom = try m.formatPrometheus(allocator);
    defer allocator.free(prom);

    try std.testing.expect(std.mem.indexOf(u8, prom, "# TYPE equiwell_http_requests_total counter") != null);
    try std.testing.expect(std.mem.indexOf(u8, prom, "equiwell_http_requests_total 1") != null);
    try std.testing.expect(std.mem.indexOf(u8, prom, "equiwell_http_requests_by_status_total{class=\"2xx\"} 1") != null);
    try std.testing.expect(std.mem.indexOf(u8, prom, "equiwell_network_bytes_total{direction=\"rx\"} 128") != null);
    try std.testing.expect(std.mem.indexOf(u8, prom, "equiwell_network_bytes_total{direction=\"tx\"} 512") != null);
}

test "RBAC 5-tier role authorization matrix" {
    const Rbac = auth.rbac.Rbac;
    const TokenPayload = auth.jwt.TokenPayload;

    const admin_tok: TokenPayload = .{ .sub = "USR-001", .name = "Admin", .email = "a@b.com", .role = .admin, .iat = 1700000000, .exp = 9999999999 };
    const insp_tok: TokenPayload = .{ .sub = "USR-002", .name = "Insp", .email = "i@b.com", .role = .health_inspector, .iat = 1700000000, .exp = 9999999999 };
    const maint_tok: TokenPayload = .{ .sub = "USR-003", .name = "Maint", .email = "m@b.com", .role = .maintenance_crew, .iat = 1700000000, .exp = 9999999999 };
    const leader_tok: TokenPayload = .{ .sub = "USR-004", .name = "Leader", .email = "l@b.com", .role = .community_leader, .iat = 1700000000, .exp = 9999999999 };
    const viewer_tok: TokenPayload = .{ .sub = "USR-005", .name = "Viewer", .email = "v@b.com", .role = .viewer, .iat = 1700000000, .exp = 9999999999 };

    try std.testing.expect(Rbac.isAdmin(admin_tok));
    try std.testing.expect(!Rbac.isAdmin(viewer_tok));

    try std.testing.expect(Rbac.isHealthOrAdmin(insp_tok));
    try std.testing.expect(!Rbac.isHealthOrAdmin(maint_tok));

    try std.testing.expect(Rbac.isMaintenanceOrAdmin(maint_tok));
    try std.testing.expect(!Rbac.isMaintenanceOrAdmin(leader_tok));

    try std.testing.expect(Rbac.isLeaderOrAdmin(leader_tok));
    try std.testing.expect(!Rbac.isLeaderOrAdmin(viewer_tok));

    try std.testing.expect(Rbac.isNonViewer(admin_tok));
    try std.testing.expect(!Rbac.isNonViewer(viewer_tok));
}

test "Database, Repositories, and Services full domain lifecycle (Zero-Leak)" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const allocator = arena.allocator();

    const db = try database.Database.init(allocator);
    const user_repo = repositories.user_repo.UserRepository.init(db);
    const bh_repo = repositories.borehole_repo.BoreholeRepository.init(db);
    const lab_repo = repositories.lab_repo.LabRepository.init(db);
    const tel_repo = repositories.telemetry_repo.TelemetryRepository.init(db);
    const alloc_repo = repositories.allocation_repo.AllocationRepository.init(db);
    const comm_repo = repositories.community_repo.CommunityRepository.init(db);

    const jwt_mgr = auth.jwt.JwtManager.init("unit-test-secret-2026", 3600);
    const user_svc = services.user_service.UserService.init(user_repo, jwt_mgr);
    const bh_svc = services.borehole_service.BoreholeService.init(bh_repo);
    const health_svc = services.health_service.HealthService.init(lab_repo, bh_repo);
    const tel_svc = services.telemetry_service.TelemetryService.init(tel_repo, bh_repo);
    const maint_svc = services.maintenance_service.MaintenanceService.init(tel_repo, bh_repo);
    const alloc_svc = services.allocation_service.AllocationService.init(alloc_repo);
    const comm_svc = services.community_service.CommunityService.init(comm_repo);
    const gmaps = integrations.google_maps.GoogleMapsAdapter.init("");
    const log_svc = services.logistics_service.LogisticsService.init(bh_repo, gmaps);
    const ai_worker = integrations.ai_worker.AiWorkerClient.init("http://127.0.0.1:5000");
    const ai_svc = services.ai_service.AiService.init(db, ai_worker);

    // 1. User Service lifecycle & duplicate prevention
    const reg = try user_svc.registerUser(allocator, "Unit Tester", "unit@equiwell.nam", "SecurePassword123!");
    try std.testing.expect(reg.user_id.len > 0);
    try std.testing.expectError(error.Conflict, user_svc.registerUser(allocator, "Dup", "unit@equiwell.nam", "SecurePassword123!"));

    const login = try user_svc.loginUser(allocator, "unit@equiwell.nam", "SecurePassword123!");
    try std.testing.expect(login.token.len > 0);
    try std.testing.expect(user_svc.updateUserRole(reg.user_id, .health_inspector));
    try std.testing.expect(user_svc.deleteUser(reg.user_id));

    // 2. Borehole Service lifecycle
    const created_bh = try bh_svc.createBorehole(allocator, "Opuwo Test Well", -18.05, 13.84, 95.0, .solar, 2400, "2026-08-19");
    try std.testing.expect(created_bh.borehole_id.len > 0);
    try std.testing.expect(bh_svc.updateBorehole(created_bh.borehole_id, "Opuwo Upgraded", 105.0, .hybrid, 3000, "2026-08-20"));
    try std.testing.expect(bh_svc.patchBorehole(created_bh.borehole_id, .maintenance_required, true));

    // 3. Health, Telemetry & Maintenance Services
    const lab_res = try health_svc.recordLabTest(allocator, "BH-1002", "USR-002", "2026-08-19", false, 0.001, 0.8, true);
    try std.testing.expect(lab_res.test_id.len > 0);
    const quota = try health_svc.getUsageQuota("BH-1002");
    try std.testing.expect(quota.monthly_quota_liters > 0);

    const tel_res = try tel_svc.ingestTelemetry(allocator, "BH-1002", 18.5, 45, 5, 12.0);
    try std.testing.expect(tel_res.telemetry_id.len > 0);
    const alerts = try maint_svc.listAlerts(allocator);
    try std.testing.expect(alerts.len >= 3);

    // 4. Allocation, Community, Logistics & AI Services
    const metrics_res = alloc_svc.getAllocationMetrics();
    try std.testing.expect(metrics_res.total_population > 0);
    const comm_res = try comm_svc.submitRequest(allocator, "Opuwo Rural", "Chief", "+26481000000", "Pump repair needed", "high");
    try std.testing.expect(comm_res.request_id.len > 0);
    const route_res = try log_svc.calculateRoute(allocator, "BH-1002");
    try std.testing.expect(route_res.distance_km > 0);
    const sug = try ai_svc.generateSuggestion(allocator, "Sesfontein Basin");
    try std.testing.expect(sug.confidence_score > 0);
}

test "JWT claim-injection immunity, expiry enforcement, and alg:none rejection" {
    const allocator = std.testing.allocator;
    const mgr = auth.jwt.JwtManager.init("audit-secret-key-2026", 3600);

    // 1. Claim-injection payload in user name MUST NOT escalate role from viewer to admin
    const malicious_name = "Bob\",\"email\":\"hack@evil.com\",\"role\":\"admin\",\"x\":\"";
    const tok = try mgr.generateToken(allocator, "USR-999", malicious_name, "bob@equiwell.nam", .viewer);
    defer allocator.free(tok);

    var decoded = mgr.verifyToken(allocator, tok);
    try std.testing.expect(decoded != null);
    if (decoded) |*p| {
        defer p.deinit(allocator);
        try std.testing.expectEqual(models.user.UserRole.viewer, p.role);
        try std.testing.expectEqualStrings(malicious_name, p.name);
        try std.testing.expectEqualStrings("bob@equiwell.nam", p.email);
    }

    // 2. Expired token (expiry_seconds = 0 => exp == now) MUST be rejected
    const expired_mgr = auth.jwt.JwtManager.init("audit-secret-key-2026", 0);
    const expired_tok = try expired_mgr.generateToken(allocator, "USR-001", "Admin", "a@b.com", .admin);
    defer allocator.free(expired_tok);
    try std.testing.expect(expired_mgr.verifyToken(allocator, expired_tok) == null);

    // 3. alg:none attack MUST be rejected
    const alg_none = "eyJhbGciOiJub25lIiwidHlwIjoiSldUIn0.eyJzdWIiOiJVU1ItMDAxIiwicm9sZSI6ImFkbWluIn0.";
    try std.testing.expect(mgr.verifyToken(allocator, alg_none) == null);
}

test "Password OS CSPRNG per-user random salt uniqueness" {
    const allocator = std.testing.allocator;
    const h1 = try auth.password.Password.hash(allocator, "IdenticalPassword123!");
    defer allocator.free(h1);
    const h2 = try auth.password.Password.hash(allocator, "IdenticalPassword123!");
    defer allocator.free(h2);

    try std.testing.expect(!std.mem.eql(u8, h1, h2));
    try std.testing.expect(auth.password.Password.verify("IdenticalPassword123!", h1));
    try std.testing.expect(auth.password.Password.verify("IdenticalPassword123!", h2));
}

test "Database degraded read-only fallback blocks non-durable writes" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const allocator = arena.allocator();

    const db = try database.Database.init(allocator);
    db.requires_durable_storage = true;
    db.pg = null;

    try std.testing.expect(db.isDegradedReadOnly());
    try std.testing.expectError(error.DatabaseUnavailable, db.ensureWritable());
}
