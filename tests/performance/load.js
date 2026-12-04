import http from 'k6/http';
import { check, sleep } from 'k6';

export const options = {
  vus: 50,
  duration: '10m',
  thresholds: {
    http_req_failed: ['rate<0.01'],
    http_req_duration: ['p(95)<500', 'p(99)<1000'],
  },
};

const BASE_URL = __ENV.BASE_URL || 'http://127.0.0.1:8080/api/v1';

export default function () {
  const res1 = http.get(`${BASE_URL}/dashboard/summary`);
  check(res1, { 'dashboard 200': (r) => r.status === 200 });

  const res2 = http.get(`${BASE_URL}/boreholes?limit=10&sort_by=yield_lph&order=desc`);
  check(res2, { 'boreholes 200': (r) => r.status === 200 });

  const res3 = http.get(`${BASE_URL}/allocation-metrics`);
  check(res3, { 'allocation 200': (r) => r.status === 200 });

  sleep(0.2);
}
