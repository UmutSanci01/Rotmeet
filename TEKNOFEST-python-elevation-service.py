"""
Google Maps Elevation API Service
Yükseklik ve Eğim (Slope/Grade) Analizi

KRİTİK ÖZELLİK: Meeting point seçiminde yokuş yukarı yürümeyi engellemek için
"""

import googlemaps
import os
from typing import List, Dict, Any, Tuple, Optional
import asyncio
from functools import lru_cache

from app.utils.geo_calculator import GeoCalculator
from app.utils.logger import setup_logger

logger = setup_logger(__name__)


class ElevationService:
    """
    Google Maps Elevation API wrapper
    
    Özellikler:
    1. Tek nokta yükseklik sorgulama
    2. Rota boyunca yükseklik profili
    3. Eğim (slope/grade) hesaplama
    4. Yokuş analizi (meeting point optimizasyonu için)
    """
    
    def __init__(self, api_key: Optional[str] = None):
        self.api_key = api_key or os.getenv('GOOGLE_MAPS_API_KEY')
        
        if not self.api_key:
            logger.warning("⚠️ Google Maps API Key not configured!")
            self.client = None
        else:
            self.client = googlemaps.Client(key=self.api_key)
            logger.info("✅ Google Maps Elevation API initialized")
        
        self.geo_calc = GeoCalculator()
    
    @lru_cache(maxsize=1000)
    async def get_elevation(
        self,
        latitude: float,
        longitude: float
    ) -> Dict[str, Any]:
        """
        Tek bir koordinat için yükseklik al
        
        Args:
            latitude: Enlem
            longitude: Boylam
        
        Returns:
            {
                'elevation': float,  # Metre
                'resolution': float,  # Veri çözünürlüğü
                'location': {'lat': float, 'lng': float}
            }
        """
        
        if not self.client:
            logger.warning("Elevation API not available, returning default")
            return {
                'elevation': 0.0,
                'resolution': 0.0,
                'location': {'lat': latitude, 'lng': longitude}
            }
        
        try:
            # Google Maps Elevation API çağrısı
            result = await asyncio.to_thread(
                self.client.elevation,
                (latitude, longitude)
            )
            
            if result and len(result) > 0:
                return {
                    'elevation': result[0]['elevation'],
                    'resolution': result[0].get('resolution', 0.0),
                    'location': result[0]['location']
                }
            
            return {
                'elevation': 0.0,
                'resolution': 0.0,
                'location': {'lat': latitude, 'lng': longitude}
            }
        
        except Exception as e:
            logger.error(f"❌ Elevation API error: {e}")
            return {
                'elevation': 0.0,
                'resolution': 0.0,
                'location': {'lat': latitude, 'lng': longitude}
            }
    
    async def analyze_route_elevation(
        self,
        points: List[Dict[str, float]]
    ) -> Dict[str, Any]:
        """
        Rota boyunca yükseklik profili ve eğim analizi
        
        KRITIK: Meeting point seçimi için kullanılır
        
        Args:
            points: [{"latitude": float, "longitude": float}, ...]
        
        Returns:
            {
                "elevations": [
                    {
                        "latitude": float,
                        "longitude": float,
                        "elevation": float,
                        "slope_grade": float,  # Yüzde (+ yokuş, - iniş)
                        "distance_from_start": float  # Metre
                    }
                ],
                "total_elevation_gain": float,  # Toplam tırmanış (metre)
                "total_elevation_loss": float,  # Toplam iniş (metre)
                "max_slope": float,  # Maksimum eğim yüzdesi
                "avg_slope": float,  # Ortalama eğim
                "uphill_segments": int,  # Yokuş yukarı segment sayısı
                "downhill_segments": int
            }
        """
        
        if not self.client:
            logger.warning("Elevation API not available")
            return self._default_elevation_analysis(points)
        
        try:
            # Google Maps Elevation API - batch request
            locations = [(p['latitude'], p['longitude']) for p in points]
            
            elevation_results = await asyncio.to_thread(
                self.client.elevation,
                locations
            )
            
            elevations = []
            total_elevation_gain = 0.0
            total_elevation_loss = 0.0
            max_slope = 0.0
            slope_sum = 0.0
            uphill_segments = 0
            downhill_segments = 0
            distance_from_start = 0.0
            
            for i, result in enumerate(elevation_results):
                elevation = result['elevation']
                
                # Eğim hesaplama (bir sonraki nokta ile)
                slope_grade = 0.0
                if i < len(elevation_results) - 1:
                    next_elevation = elevation_results[i + 1]['elevation']
                    
                    # Mesafe hesaplama
                    distance = self.geo_calc.haversine_distance(
                        points[i]['latitude'],
                        points[i]['longitude'],
                        points[i + 1]['latitude'],
                        points[i + 1]['longitude']
                    )
                    
                    if distance > 0:
                        elevation_diff = next_elevation - elevation
                        slope_grade = (elevation_diff / distance) * 100  # Yüzde
                        
                        # Tırmanış/iniş
                        if elevation_diff > 0:
                            total_elevation_gain += elevation_diff
                            uphill_segments += 1
                        elif elevation_diff < 0:
                            total_elevation_loss += abs(elevation_diff)
                            downhill_segments += 1
                        
                        # Maksimum eğim
                        max_slope = max(max_slope, abs(slope_grade))
                        slope_sum += slope_grade
                        
                        distance_from_start += distance
                
                elevations.append({
                    'latitude': points[i]['latitude'],
                    'longitude': points[i]['longitude'],
                    'elevation': round(elevation, 2),
                    'slope_grade': round(slope_grade, 2),
                    'distance_from_start': round(distance_from_start, 2)
                })
            
            avg_slope = slope_sum / max(len(elevations) - 1, 1)
            
            logger.info(
                f"📊 Elevation analysis: "
                f"Gain={total_elevation_gain:.1f}m, "
                f"Loss={total_elevation_loss:.1f}m, "
                f"MaxSlope={max_slope:.1f}%"
            )
            
            return {
                'elevations': elevations,
                'total_elevation_gain': round(total_elevation_gain, 2),
                'total_elevation_loss': round(total_elevation_loss, 2),
                'max_slope': round(max_slope, 2),
                'avg_slope': round(avg_slope, 2),
                'uphill_segments': uphill_segments,
                'downhill_segments': downhill_segments
            }
        
        except Exception as e:
            logger.error(f"❌ Route elevation analysis error: {e}")
            return self._default_elevation_analysis(points)
    
    def _default_elevation_analysis(self, points: List[Dict]) -> Dict[str, Any]:
        """Fallback: Elevation API olmadan default değerler"""
        return {
            'elevations': [
                {
                    'latitude': p['latitude'],
                    'longitude': p['longitude'],
                    'elevation': 0.0,
                    'slope_grade': 0.0,
                    'distance_from_start': 0.0
                }
                for p in points
            ],
            'total_elevation_gain': 0.0,
            'total_elevation_loss': 0.0,
            'max_slope': 0.0,
            'avg_slope': 0.0,
            'uphill_segments': 0,
            'downhill_segments': 0
        }
    
    async def find_flat_meeting_points(
        self,
        passenger_locations: List[Dict[str, float]],
        max_slope_threshold: float = 3.0
    ) -> List[Dict[str, Any]]:
        """
        Yolcular için düz (yokuşsuz) meeting point'ler öner
        
        KRITIK ALGORITMA: Yokuş yukarı yürümeyi engelleyen akıllı seçim
        
        Args:
            passenger_locations: Yolcu konumları
            max_slope_threshold: Maksimum kabul edilebilir eğim (%)
        
        Returns:
            [
                {
                    "coordinates": GeoPoint,
                    "elevation": float,
                    "slope_grade": float,
                    "assigned_passengers": List[str],
                    "walking_penalty": float  # Eğim ceza skoru
                }
            ]
        """
        
        # TODO: K-means clustering + elevation filtering
        # 1. Yolcuları coğrafi olarak grupla (K-means)
        # 2. Her grup için merkez noktayı bul
        # 3. Merkez noktanın yüksekliğini al
        # 4. Yolcuların merkeze yürürken yokuş çıkıp çıkmadığını kontrol et
        # 5. Eğer yokuş varsa, alternatif düz nokta öner
        
        logger.info(
            f"🎯 Finding flat meeting points for {len(passenger_locations)} passengers"
        )
        
        suggested_points = []
        
        # Basit implementasyon (stub)
        for i, location in enumerate(passenger_locations):
            elevation_data = await self.get_elevation(
                location['latitude'],
                location['longitude']
            )
            
            suggested_points.append({
                'point_id': f'suggested_{i}',
                'coordinates': location,
                'elevation': elevation_data['elevation'],
                'slope_grade': 0.0,  # TODO: Calculate from nearby points
                'assigned_passengers': [f'passenger_{i}'],
                'walking_penalty': 0.0
            })
        
        return suggested_points
