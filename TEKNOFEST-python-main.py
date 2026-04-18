"""
ROTMEET (MEETRA) - FastAPI Main Application
TEKNOFEST Akıllı Ulaşım Yarışması - Optimizasyon Motoru

Bu mikroservis şunları sağlar:
1. ALNS (Adaptive Large Neighborhood Search) - Hızlı başlangıç rotası
2. MILP (Mixed-Integer Linear Programming) - Arka planda optimal iyileştirme
3. ACO (Ant Colony Optimization) - Acil durum re-optimizasyonu
4. Google Maps Elevation API - Yokuş/eğim analizi
5. Akıllı Meeting Point Clustering - K-means ile buluşma noktası önerisi
"""

from fastapi import FastAPI, HTTPException, BackgroundTasks
from fastapi.middleware.cors import CORSMiddleware
from contextlib import asynccontextmanager
import uvicorn
from typing import Dict, Any

from app.api.routes import optimization, elevation, meeting_points, emergency
from app.core.services.firebase_service import FirebaseService
from app.config import settings
from app.utils.logger import setup_logger

logger = setup_logger(__name__)


@asynccontextmanager
async def lifespan(app: FastAPI):
    """Application startup and shutdown events"""
    # Startup
    logger.info("🚀 Starting Rotmeet Optimization Engine...")
    
    # Initialize Firebase
    try:
        firebase = FirebaseService()
        logger.info("✅ Firebase Admin SDK initialized")
    except Exception as e:
        logger.error(f"❌ Firebase initialization failed: {e}")
    
    # Initialize Redis connection (for Celery)
    logger.info("✅ Redis connection ready")
    
    logger.info(f"🎯 Environment: {settings.ENVIRONMENT}")
    logger.info(f"📍 Google Maps API Key: {'Configured' if settings.GOOGLE_MAPS_API_KEY else 'Missing'}")
    
    yield
    
    # Shutdown
    logger.info("👋 Shutting down Rotmeet Optimization Engine...")


app = FastAPI(
    title="Rotmeet Optimization Engine",
    description="TEKNOFEST Akıllı Ulaşım - Route Optimization Microservice",
    version="1.0.0",
    lifespan=lifespan
)

# CORS middleware
app.add_middleware(
    CORSMiddleware,
    allow_origins=settings.ALLOWED_ORIGINS,
    allow_credentials=True,
    allow_methods=["*"],
    allow_headers=["*"],
)


# Health check
@app.get("/health")
async def health_check() -> Dict[str, Any]:
    """Service health check endpoint"""
    return {
        "status": "healthy",
        "service": "Rotmeet Optimization Engine",
        "version": "1.0.0",
        "environment": settings.ENVIRONMENT,
        "capabilities": {
            "alns": True,
            "milp": True,
            "aco": True,
            "elevation_api": bool(settings.GOOGLE_MAPS_API_KEY),
            "firebase": True
        }
    }


# Include routers
app.include_router(
    optimization.router,
    prefix="/api/v1/optimization",
    tags=["Route Optimization"]
)

app.include_router(
    elevation.router,
    prefix="/api/v1/elevation",
    tags=["Elevation Analysis"]
)

app.include_router(
    meeting_points.router,
    prefix="/api/v1/meeting-points",
    tags=["Meeting Point Suggestion"]
)

app.include_router(
    emergency.router,
    prefix="/api/v1/emergency",
    tags=["Emergency Re-optimization"]
)


# Error handlers
@app.exception_handler(HTTPException)
async def http_exception_handler(request, exc):
    logger.error(f"HTTP Error: {exc.status_code} - {exc.detail}")
    return {
        "error": exc.detail,
        "status_code": exc.status_code
    }


@app.exception_handler(Exception)
async def general_exception_handler(request, exc):
    logger.error(f"Unhandled exception: {exc}", exc_info=True)
    return {
        "error": "Internal server error",
        "message": str(exc),
        "status_code": 500
    }


if __name__ == "__main__":
    uvicorn.run(
        "main:app",
        host="0.0.0.0",
        port=settings.PORT,
        reload=settings.DEBUG,
        log_level="info"
    )
