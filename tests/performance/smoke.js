import http from 'k6/http';
import { check, sleep } from 'k6';

export const options = {
  vus: 1,
  iterations: 10,
  thresholds: {
    http_req_failed: ['rate<0.01'],
    http_req_duration: ['p(95)<500', 'p(99)<1000'],
  },
};

const BASE_URL = __ENV.BASE_URL || 'http://127.0.0.1:8080/api/v1';

export default function () {
  const healthRes = http.get(`${BASE_URL}/health`);
  check(healthRes, { 'health 200': (r) => r.status === 200 });

  const sumRes = http.get(`${BASE_URL}/dashboard/summary`);
  check(sumRes, { 'summary 200': (r) => r.status === 200 });

  const bhRes = http.get(`${BASE_URL}/boreholes?limit=5&envelope=true`);
  check(bhRes, { 'boreholes 200': (r) => r.status === 200 });

  const metRes = http.get(`${BASE_URL}/metrics/prometheus`);
  check(metRes, { 'metrics 200': (r) => r.status === 200 });

  sleep(0.1);
}
