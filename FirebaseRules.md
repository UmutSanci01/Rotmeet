rules_version = '2';

service cloud.firestore {
  match /databases/{database}/documents {

    // KULLANICI GİRİŞ KONTROLÜ
    function isAuth() {
      return request.auth != null;
    }

    // 1. PROFİLLER (users, driver_user)
    match /users/{userId} {
      // OKUMA: Kişi sadece kendi profilini VEYA Admin kendi şirketindeki kullanıcıları okuyabilir
			allow read: if isAuth() && (
        request.auth.uid == userId || 
        resource.data.get('owner_id', '') == request.auth.uid
      );
      
      // OLUŞTURMA (KAYIT): Kişi kendi kaydını oluşturabilir VEYA Admin kendi şirketi için kullanıcı açabilir
      allow create: if isAuth() && (
        request.auth.uid == userId ||
        request.resource.data.owner_id == request.auth.uid
      );
      
      // GÜNCELLEME/SİLME: Kişi kendini güncelleyebilir VEYA Admin kendi eklediği kullanıcıyı düzenleyebilir/silebilir
      allow update, delete: if isAuth() && (
        request.auth.uid == userId || 
        resource.data.owner_id == request.auth.uid
      );
    }
    
    match /driver_user/{driverId} {
      allow read: if isAuth();
      allow write: if isAuth() && request.auth.uid == driverId;
    }

    // 2. KONUM VE TAKİP VERİLERİ
    match /live_locations/{docId} {
      allow read: if isAuth();
      allow create: if isAuth() && request.resource.data.owner_id == request.auth.uid;
      allow update, delete: if isAuth() && resource.data.owner_id == request.auth.uid;
    }
    match /driver_locations/{docId} {
      allow read: if isAuth();
      allow create: if isAuth() && request.resource.data.owner_id == request.auth.uid;
      allow update, delete: if isAuth() && resource.data.owner_id == request.auth.uid;
    }
    match /user_locations/{docId} {
      allow read: if isAuth();
      allow create: if isAuth() && request.resource.data.owner_id == request.auth.uid;
      allow update, delete: if isAuth() && resource.data.owner_id == request.auth.uid;
    }
    match /proximity_events/{docId} {
      allow read: if isAuth();
      allow create: if isAuth() && request.resource.data.owner_id == request.auth.uid;
      allow update, delete: if isAuth() && resource.data.owner_id == request.auth.uid;
    }

    // 3. ADMİN VE SİSTEM VERİLERİ (routes, routes_finished, station_locations)
    match /routes/{docId} {
      // KİLİT NOKTA: Rota İzolasyonu
      allow read: if isAuth() && (
        resource.data.get('owner_id', '') == request.auth.uid ||   
        resource.data.get('driver_id', '') == request.auth.uid ||  
        request.auth.uid in resource.data.get('user_ids', []) // Liste yoksa çökmesin, boş liste [] varsaysın
      );
      allow create: if isAuth() && request.resource.data.owner_id == request.auth.uid;
      allow update, delete: if isAuth() && (
        !("owner_id" in resource.data) || resource.data.owner_id == null || resource.data.owner_id == request.auth.uid
      );
    }
    
    match /routes_finished/{docId} {
      allow read: if isAuth();
      allow create: if isAuth() && request.resource.data.owner_id == request.auth.uid;
      allow update, delete: if isAuth() && (
        !("owner_id" in resource.data) || resource.data.owner_id == null || resource.data.owner_id == request.auth.uid
      );
    }
    
    match /station_locations/{docId} {
      allow read: if isAuth();
      allow create: if isAuth() && request.resource.data.owner_id == request.auth.uid;
      allow update, delete: if isAuth() && (
        !("owner_id" in resource.data) || resource.data.owner_id == null || resource.data.owner_id == request.auth.uid
      );
    }

    // 4. MESAJLAR (messages)
    match /messages/{messageId} {
      allow read: if isAuth() && 
                  request.auth.uid in [resource.data.fromUserId, resource.data.toUserId];
      allow create: if isAuth() && 
                    request.auth.uid == request.resource.data.fromUserId &&
                    (request.resource.data.toUserId in request.auth.token.claims || request.resource.data.toUserId != null);
      allow update, delete: if isAuth() && 
                            request.auth.uid == resource.data.fromUserId;
    }

    // GÜVENLİK KİLİDİ (Tanımsız tüm koleksiyonları dışa kapatır)
    match /{document=**} {
      allow read, write: if false; 
    }
  }
}