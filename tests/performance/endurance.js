import http from 'k6/http';
import { check, sleep } from 'k6';

export const options = {
  vus: 50,
  duration: '60m',
  thresholds: {
    http_req_failed: ['rate<0.01'],
    http_req_duration: ['p(95)<500', 'p(99)<1000'],
  },
};

const BASE_URL = __ENV.BASE_URL || 'http://127.0.0.1:8080/api/v1';

export default function () {
  const r1 = http.get(`${BASE_URL}/dashboard/summary`);
  check(r1, { 'summary 200': (r) => r.status === 200 });

  const r2 = http.get(`${BASE_URL}/boreholes?limit=10`);
  check(r2, { 'boreholes 200': (r) => r.status === 200 });

  const r3 = http.get(`${BASE_URL}/metrics`);
  check(r3, { 'metrics 200': (r) => r.status === 200 });

  sleep(0.25);
}
