//
//  LocationCatalog.swift
//  USGS
//
//  Created by Jonathan Melitski on 5/27/25.
//

internal import FirebaseDatabase

extension SharedViewModel {
    public func loadAllLocationsFromFirebase() {
        let db = Database.database(url: "https://streamside-2b8f1-default-rtdb.firebaseio.com/")
        db.isPersistenceEnabled = true
        let reference = db.reference(withPath: "/all_usgs_locations")
        reference.observe(.value) { snapshot in
            var locs: [BasicLocation] = []
            for child in snapshot.children {
                if let childSnap = child as? DataSnapshot,
                   let name = childSnap.childSnapshot(forPath: "name").value as? String,
                   let id = childSnap.childSnapshot(forPath: "id").value as? String,
                   let state = childSnap.childSnapshot(forPath: "state").value as? String,
                   let lat = childSnap.childSnapshot(forPath: "geo").childSnapshot(forPath: "latitude").value as? Double,
                   let long = childSnap.childSnapshot(forPath: "geo").childSnapshot(forPath: "longitude").value as? Double {
                    locs.append(.init(id: id, name: name, state: state, geo: BasicLocationGeo(latitude: lat, longitude: long)))
                } else {
                     print("Brokey!")
                }
            }

            self.allLocations = locs
        }
    }
}
