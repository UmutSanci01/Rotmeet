/**
 * ROTMEET (MEETRA) - Node.js IoT Hub & Route Activation Service
 * TEKNOFEST Akıllı Ulaşım Yarışması
 * 
 * KRITIK ÖZELLIKLER:
 * 1. BLE/NFC Check-in webhook'ları
 * 2. OBD-II telemetri data collector
 * 3. Route Activation (Şoför rotayı aktif eder → Yolculara FCM push)
 * 4. Real-time WebSocket server (Live tracking)
 * 5. Firebase Cloud Messaging (FCM)
 */

import express, { Application, Request, Response, NextFunction } from 'express';
import cors from 'cors';
import helmet from 'helmet';
import compression from 'compression';
import { createServer } from 'http';
import { Server as WebSocketServer } from 'ws';
import dotenv from 'dotenv';

import { initializeFirebase } from './config/firebase.config';
import { logger } from './shared/utils/logger.util';
import { errorHandler } from './shared/middleware/error-handler.middleware';

// Route imports
import authRoutes from './modules/auth/auth.routes';
import iotRoutes from './modules/iot/iot.routes';
import tripsRoutes from './modules/trips/trips.routes';
import notificationsRoutes from './modules/notifications/notifications.routes';
import vehiclesRoutes from './modules/vehicles/vehicles.routes';
import routesRoutes from './modules/routes/routes.routes';

// Services
import { WebSocketService } from './services/websocket.service';
import { MQTTService } from './services/mqtt.service';

dotenv.config();

const app: Application = express();
const PORT = process.env.PORT || 3000;

// Security & Performance Middleware
app.use(helmet());
app.use(compression());
app.use(cors({
  origin: process.env.ALLOWED_ORIGINS?.split(',') || '*',
  credentials: true
}));

// Body parsers
app.use(express.json({ limit: '10mb' }));
app.use(express.urlencoded({ extended: true, limit: '10mb' }));

// Request logging
app.use((req: Request, res: Response, next: NextFunction) => {
  logger.info(`${req.method} ${req.path}`, {
    ip: req.ip,
    userAgent: req.get('user-agent')
  });
  next();
});

// Health check
app.get('/health', (req: Request, res: Response) => {
  res.json({
    status: 'healthy',
    service: 'Rotmeet Node.js Backend',
    version: '1.0.0',
    timestamp: new Date().toISOString(),
    uptime: process.uptime()
  });
});

// API Routes
app.use('/api/v1/auth', authRoutes);
app.use('/api/v1/iot', iotRoutes);
app.use('/api/v1/trips', tripsRoutes);
app.use('/api/v1/notifications', notificationsRoutes);
app.use('/api/v1/vehicles', vehiclesRoutes);
app.use('/api/v1/routes', routesRoutes);

// 404 handler
app.use((req: Request, res: Response) => {
  res.status(404).json({
    error: 'Endpoint not found',
    path: req.path
  });
});

// Error handler (must be last)
app.use(errorHandler);

// Initialize services
async function startServer() {
  try {
    // Initialize Firebase Admin SDK
    initializeFirebase();
    logger.info('✅ Firebase Admin SDK initialized');
    
    // Create HTTP server
    const httpServer = createServer(app);
    
    // Initialize WebSocket server for real-time tracking
    const wsService = new WebSocketService(httpServer);
    logger.info('✅ WebSocket server initialized');
    
    // Initialize MQTT service for IoT devices
    const mqttService = new MQTTService();
    await mqttService.connect();
    logger.info('✅ MQTT service connected');
    
    // Start HTTP server
    httpServer.listen(PORT, () => {
      logger.info(`🚀 Rotmeet Backend running on port ${PORT}`);
      logger.info(`📍 Environment: ${process.env.NODE_ENV || 'development'}`);
    });
    
    // Graceful shutdown
    process.on('SIGTERM', async () => {
      logger.info('SIGTERM received, shutting down gracefully...');
      
      await mqttService.disconnect();
      httpServer.close(() => {
        logger.info('Server closed');
        process.exit(0);
      });
    });
    
  } catch (error) {
    logger.error('❌ Server startup failed:', error);
    process.exit(1);
  }
}

startServer();

export default app;
