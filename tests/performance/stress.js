import http from 'k6/http';
import { check, sleep } from 'k6';

export const options = {
  stages: [
    { duration: '2m', target: 50 },
    { duration: '3m', target: 100 },
    { duration: '3m', target: 150 },
    { duration: '2m', target: 200 },
    { duration: '1m', target: 0 },
  ],
  thresholds: {
    http_req_failed: ['rate<0.01'],
    http_req_duration: ['p(95)<500', 'p(99)<1000'],
  },
};

const BASE_URL = __ENV.BASE_URL || 'http://127.0.0.1:8080/api/v1';

export default function () {
  const r1 = http.get(`${BASE_URL}/boreholes/BH-1002`);
  check(r1, { 'bh detail 200': (r) => r.status === 200 });

  const r2 = http.get(`${BASE_URL}/factors`);
  check(r2, { 'factors 200': (r) => r.status === 200 });

  sleep(0.1);
}
