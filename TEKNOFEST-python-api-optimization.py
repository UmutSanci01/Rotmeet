"""
FastAPI Router - Route Optimization Endpoints
ALNS + MILP Pipeline
"""

from fastapi import APIRouter, BackgroundTasks, HTTPException
from typing import Dict, Any
import time

from app.schemas.optimization_request import OptimizationRequest, OptimizationResponse
from app.core.algorithms.alns.alns_optimizer import ALNSOptimizer
from app.core.algorithms.milp.milp_optimizer import MILPOptimizer
from app.core.services.firebase_service import FirebaseService
from app.utils.logger import setup_logger

router = APIRouter()
logger = setup_logger(__name__)

alns_optimizer = ALNSOptimizer()
milp_optimizer = MILPOptimizer()
firebase_service = FirebaseService()


@router.post("/optimize", response_model=OptimizationResponse)
async def optimize_route(
    request: OptimizationRequest,
    background_tasks: BackgroundTasks
) -> Dict[str, Any]:
    """
    Rota Optimizasyonu - 2 Aşamalı Pipeline
    
    AŞAMA 1: ALNS (Hızlı başlangıç, 1-2 saniye)
    - Kullanıcıya hemen sonuç döner
    - Meeting point'ler belirlenir
    - Rota sıralaması yapılır
    
    AŞAMA 2: MILP (Arka planda optimal iyileştirme, 30-60 saniye)
    - Background task olarak çalışır
    - Sonuç Firebase'e yazılır
    - Optimize edilmiş rota kullanıcıya bildirim ile iletilir
    
    Args:
        request: Route optimization request
        - algorithm: 'ALNS', 'MILP', 'HYBRID'
        - passengers: List of passenger locations
        - vehicle_capacity: Max passenger count
        - constraints: Time windows, max distance, etc.
    
    Returns:
        OptimizationResponse with optimized route and meeting points
    """
    
    start_time = time.time()
    logger.info(f"🔧 Route optimization request: Algorithm={request.algorithm}")
    
    try:
        # AŞAMA 1: ALNS ile hızlı başlangıç çözümü
        logger.info("⚡ Running ALNS for initial solution...")
        alns_result = await alns_optimizer.optimize(
            passengers=request.passengers,
            vehicle_capacity=request.vehicle_capacity,
            constraints=request.constraints,
            max_iterations=1000
        )
        
        alns_time = time.time() - start_time
        logger.info(f"✅ ALNS completed in {alns_time:.2f}s, Objective: {alns_result['objective_value']}")
        
        # HYBRID mod: ALNS sonucunu döndür, arka planda MILP çalıştır
        if request.algorithm == 'HYBRID':
            # Background task: MILP iyileştirmesi
            background_tasks.add_task(
                improve_with_milp,
                route_id=request.route_id,
                alns_solution=alns_result,
                request=request
            )
            
            return OptimizationResponse(
                success=True,
                route_id=request.route_id,
                algorithm='ALNS',
                meeting_points=alns_result['meeting_points'],
                route_segments=alns_result['route_segments'],
                total_distance=alns_result['total_distance'],
                estimated_duration=alns_result['estimated_duration'],
                objective_value=alns_result['objective_value'],
                computation_time_ms=int(alns_time * 1000),
                background_improvement=True,
                message="ALNS solution returned. MILP improvement running in background."
            )
        
        # Sadece ALNS
        elif request.algorithm == 'ALNS':
            return OptimizationResponse(
                success=True,
                route_id=request.route_id,
                algorithm='ALNS',
                meeting_points=alns_result['meeting_points'],
                route_segments=alns_result['route_segments'],
                total_distance=alns_result['total_distance'],
                estimated_duration=alns_result['estimated_duration'],
                objective_value=alns_result['objective_value'],
                computation_time_ms=int(alns_time * 1000)
            )
        
        # Sadece MILP (yavaş ama optimal)
        elif request.algorithm == 'MILP':
            logger.info("🎯 Running MILP for optimal solution...")
            milp_result = await milp_optimizer.optimize(
                passengers=request.passengers,
                vehicle_capacity=request.vehicle_capacity,
                constraints=request.constraints,
                time_limit_seconds=60
            )
            
            total_time = time.time() - start_time
            logger.info(f"✅ MILP completed in {total_time:.2f}s")
            
            return OptimizationResponse(
                success=True,
                route_id=request.route_id,
                algorithm='MILP',
                meeting_points=milp_result['meeting_points'],
                route_segments=milp_result['route_segments'],
                total_distance=milp_result['total_distance'],
                estimated_duration=milp_result['estimated_duration'],
                objective_value=milp_result['objective_value'],
                computation_time_ms=int(total_time * 1000),
                optimal=True
            )
    
    except Exception as e:
        logger.error(f"❌ Optimization failed: {e}", exc_info=True)
        raise HTTPException(status_code=500, detail=f"Optimization failed: {str(e)}")


async def improve_with_milp(route_id: str, alns_solution: Dict, request: OptimizationRequest):
    """
    Background task: MILP ile iyileştirme
    Sonuç Firebase'e yazılır, kullanıcıya bildirim gönderilir
    """
    try:
        logger.info(f"🔄 Starting MILP improvement for route {route_id}")
        
        milp_result = await milp_optimizer.optimize(
            passengers=request.passengers,
            vehicle_capacity=request.vehicle_capacity,
            constraints=request.constraints,
            warm_start=alns_solution,  # ALNS çözümünden başla
            time_limit_seconds=60
        )
        
        # Firebase'e yaz
        await firebase_service.update_route_optimization(
            route_id=route_id,
            optimization_result=milp_result,
            algorithm='MILP'
        )
        
        # TODO: FCM bildirimi gönder (Node.js mikroservisi çağır)
        logger.info(f"✅ MILP improvement completed for route {route_id}")
        
    except Exception as e:
        logger.error(f"❌ MILP improvement failed for route {route_id}: {e}")


@router.get("/status/{route_id}")
async def get_optimization_status(route_id: str) -> Dict[str, Any]:
    """Optimizasyon durumu sorgulama"""
    try:
        route_data = await firebase_service.get_route(route_id)
        
        if not route_data:
            raise HTTPException(status_code=404, detail="Route not found")
        
        optimization = route_data.get('optimizationMetadata', {})
        
        return {
            "route_id": route_id,
            "algorithm": optimization.get('algorithm'),
            "last_optimized": optimization.get('lastOptimizedAt'),
            "objective_value": optimization.get('objectiveValue'),
            "constraints_satisfied": optimization.get('constraintsSatisfied'),
            "status": "completed" if optimization else "pending"
        }
    
    except Exception as e:
        logger.error(f"❌ Status query failed: {e}")
        raise HTTPException(status_code=500, detail=str(e))
