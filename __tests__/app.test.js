process.env.NODE_ENV = 'test';
const request = require('supertest');
const app = require('../src/app');

describe('DevOps Lab 2 API', () => {
  test('GET / returns welcome message, version and hostname', async () => {
    const res = await request(app).get('/');
    expect(res.statusCode).toBe(200);
    expect(res.body.success).toBe(true);
    expect(res.body).toHaveProperty('version');
    expect(res.body).toHaveProperty('hostname');
  });

  test('GET /health returns healthy', async () => {
    const res = await request(app).get('/health');
    expect(res.statusCode).toBe(200);
    expect(res.body.status).toBe('healthy');
  });

  test('GET /about returns project info', async () => {
    const res = await request(app).get('/about');
    expect(res.statusCode).toBe(200);
    expect(res.body.project).toBe('DevOps Lab 2');
  });

  test('unknown route returns 404', async () => {
    const res = await request(app).get('/does-not-exist');
    expect(res.statusCode).toBe(404);
  });
});
