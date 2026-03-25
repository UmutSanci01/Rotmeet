import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

/// ✅ DOĞRU SCROLL PATTERNİ - HAMİTA ÜSTTE, SCROLL YAPINCA KAYBOLUR
///
/// Bu örnek şunları gösterir:
/// 1. Tek bir scroll widget (SingleChildScrollView)
/// 2. Harita sabit yükseklikte (300px) ve scroll ile kaybolur
/// 3. Alt listeler shrinkWrap: true, physics: NeverScrollableScrollPhysics()
/// 4. Nested scroll YOK
/// 5. Harita sticky/fixed DEĞİL

class ScrollPatternExample extends StatelessWidget {
  const ScrollPatternExample({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Scroll Pattern Örneği')),

      // ✅ TEK BİR SCROLL WİDGET - Tüm sayfa scroll edilir
      body: SingleChildScrollView(
        child: Column(
          children: [
            // ============================================
            // 📍 1. HARİTA - SABİT YÜKSEKLİKTE, SCROLL İLE KAYBOLUR
            // ============================================
            SizedBox(
              height: 300, // ✅ Sabit yükseklik (zorunlu)
              child: _buildMap(),
            ),

            // ============================================
            // 📋 2. İÇERİK ALANI - Listeler, kartlar vs.
            // ============================================
            Padding(
              padding: const EdgeInsets.all(16.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Başlık
                  const Text(
                    'Rotalar',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 12),

                  // ✅ LİSTE 1 - shrinkWrap + NeverScrollable
                  ListView.builder(
                    shrinkWrap: true, // ✅ ZORUNLU - İçerik kadar yer kaplasın
                    physics:
                        const NeverScrollableScrollPhysics(), // ✅ ZORUNLU - Kendi scroll etmesin
                    itemCount: 5,
                    itemBuilder: (context, index) {
                      return _buildRouteCard(index);
                    },
                  ),

                  const SizedBox(height: 24),
                  const Divider(),
                  const SizedBox(height: 24),

                  // Başlık 2
                  const Text(
                    'Duraklar',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 12),

                  // ✅ LİSTE 2 - shrinkWrap + NeverScrollable
                  ListView.builder(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    itemCount: 10,
                    itemBuilder: (context, index) {
                      return _buildStopCard(index);
                    },
                  ),

                  const SizedBox(height: 24),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Harita widgeti - OpenStreetMap ile
  Widget _buildMap() {
    return FlutterMap(
      options: MapOptions(
        initialCenter: const LatLng(41.0082, 28.9784), // İstanbul
        initialZoom: 13.0,
      ),
      children: [
        // OpenStreetMap tile layer
        TileLayer(
          urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
          userAgentPackageName: 'com.example.app',
        ),

        // Örnek marker
        MarkerLayer(
          markers: [
            Marker(
              point: const LatLng(41.0082, 28.9784),
              width: 80,
              height: 80,
              child: const Icon(Icons.location_on, color: Colors.red, size: 40),
            ),
          ],
        ),

        // Örnek polyline (rota)
        PolylineLayer(
          polylines: [
            Polyline(
              points: [
                const LatLng(41.0082, 28.9784),
                const LatLng(41.0152, 28.9894),
                const LatLng(41.0202, 28.9944),
              ],
              strokeWidth: 4.0,
              color: Colors.blue,
            ),
          ],
        ),
      ],
    );
  }

  /// Örnek rota kartı
  Widget _buildRouteCard(int index) {
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: ExpansionTile(
        leading: const Icon(Icons.route, color: Colors.blue),
        title: Text('Rota ${index + 1}'),
        subtitle: Text('${(index + 3) * 2} durak'),
        children: [
          Padding(
            padding: const EdgeInsets.all(16.0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Durak Listesi',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 8),
                // ✅ İçteki liste de shrinkWrap + NeverScrollable
                ListView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: 3,
                  itemBuilder: (context, stopIndex) {
                    return ListTile(
                      dense: true,
                      leading: const Icon(Icons.place, size: 16),
                      title: Text('Durak ${stopIndex + 1}'),
                      trailing: Text('${(stopIndex + 1) * 2} km'),
                    );
                  },
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// Örnek durak kartı
  Widget _buildStopCard(int index) {
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        leading: CircleAvatar(
          backgroundColor: Colors.green,
          child: Text('${index + 1}'),
        ),
        title: Text('Durak ${index + 1}'),
        subtitle: Text('${(index + 1) * 0.5} km uzaklıkta'),
        trailing: const Icon(Icons.chevron_right),
        onTap: () {
          // Durak detayı
        },
      ),
    );
  }
}

// ============================================
// ALTERNATİF YÖNTEM: CustomScrollView ile SliverToBoxAdapter
// ============================================

class ScrollPatternExampleSliver extends StatelessWidget {
  const ScrollPatternExampleSliver({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Sliver Scroll Pattern')),

      // ✅ CustomScrollView - Daha performanslı (lazy loading)
      body: CustomScrollView(
        slivers: [
          // 📍 1. HARİTA - SliverToBoxAdapter ile
          SliverToBoxAdapter(child: SizedBox(height: 300, child: _buildMap())),

          // 📋 2. İÇERİK BAŞLIĞI
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.all(16.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: const [
                  Text(
                    'Rotalar',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                  ),
                  SizedBox(height: 12),
                ],
              ),
            ),
          ),

          // 📋 3. LİSTE - SliverList ile (lazy loading)
          SliverList(
            delegate: SliverChildBuilderDelegate((context, index) {
              return _buildRouteCard(index);
            }, childCount: 5),
          ),

          // Spacer
          const SliverToBoxAdapter(child: SizedBox(height: 24)),

          // 📋 4. DURAKLAR BAŞLIĞI
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.all(16.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: const [
                  Divider(),
                  SizedBox(height: 24),
                  Text(
                    'Duraklar',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                  ),
                  SizedBox(height: 12),
                ],
              ),
            ),
          ),

          // 📋 5. DURAKLAR LİSTESİ
          SliverList(
            delegate: SliverChildBuilderDelegate((context, index) {
              return _buildStopCard(index);
            }, childCount: 10),
          ),

          // Alt boşluk
          const SliverToBoxAdapter(child: SizedBox(height: 24)),
        ],
      ),
    );
  }

  Widget _buildMap() {
    return FlutterMap(
      options: MapOptions(
        initialCenter: const LatLng(41.0082, 28.9784),
        initialZoom: 13.0,
      ),
      children: [
        TileLayer(
          urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
          userAgentPackageName: 'com.example.app',
        ),
        MarkerLayer(
          markers: [
            Marker(
              point: const LatLng(41.0082, 28.9784),
              width: 80,
              height: 80,
              child: const Icon(Icons.location_on, color: Colors.red, size: 40),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildRouteCard(int index) {
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      child: ListTile(
        leading: const Icon(Icons.route, color: Colors.blue),
        title: Text('Rota ${index + 1}'),
        subtitle: Text('${(index + 3) * 2} durak'),
      ),
    );
  }

  Widget _buildStopCard(int index) {
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: ListTile(
        leading: CircleAvatar(
          backgroundColor: Colors.green,
          child: Text('${index + 1}'),
        ),
        title: Text('Durak ${index + 1}'),
        trailing: const Icon(Icons.chevron_right),
      ),
    );
  }
}

// ============================================
// ÖZET VE KURALLAR
// ============================================
/*

✅ YAPILACAKLAR:
1. SingleChildScrollView veya CustomScrollView kullan (tek scroll)
2. Haritaya sabit yükseklik ver (örn: 300-360px)
3. ListView.builder'larda:
   - shrinkWrap: true
   - physics: NeverScrollableScrollPhysics()
4. Column içindeki widget'lar normal akışta olsun

❌ YAPILMAYACAKLAR:
1. Haritayı Expanded içine koyma
2. ListView'ları Expanded'a sarma
3. Nested scroll (ListView içinde ListView)
4. Haritayı Stack + Positioned ile sabitleme
5. NestedScrollView kullanma

🎯 SONUÇ:
- Harita üstte durur
- Scroll yapınca harita yukarı kayar ve gözükten çıkar
- Liste alanı sürekli scroll edilebilir
- Tek scroll view mantığı ile akıcı çalışır

📱 PERFORMANS İPUÇLARI:
- Çok uzun listeler için CustomScrollView + SliverList tercih et (lazy loading)
- ExpansionTile içindeki listeler de shrinkWrap kullanmalı
- Harita tile'ları için CancellableNetworkTileProvider kullan (web)

*/
