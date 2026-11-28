const express = require('express');
const os = require('os');
const router = express.Router();

// Home route — reports version + pod hostname so rolling updates,
// rollbacks and load balancing across replicas are visible.
router.get('/', (req, res) => {
  res.json({
    success: true,
    message: 'Welcome to DevOps Lab 2 - Containerization & Kubernetes Orchestration',
    appName: process.env.APP_NAME || 'devops-lab2-app',
    version: process.env.APP_VERSION || 'v1',
    hostname: os.hostname(),
    environment: process.env.NODE_ENV || 'development',
    timestamp: new Date().toISOString(),
  });
});

// About route
router.get('/about', (req, res) => {
  res.json({
    success: true,
    project: 'DevOps Lab 2',
    description: 'Node.js + Express app containerized with Docker and orchestrated on Kubernetes (Minikube)',
    stack: ['Node.js', 'Express', 'Docker', 'Docker Compose', 'Kubernetes', 'Minikube', 'GitHub Actions'],
  });
});

module.exports = router;
