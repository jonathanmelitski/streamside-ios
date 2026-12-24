//
//  LocationManager.swift
//  USGS
//
//  Created by Jonathan Melitski on 1/10/26.
//

import CoreLocation
import SwiftUI

class LocationManager: NSObject, ObservableObject, CLLocationManagerDelegate {
    static let shared = LocationManager()
    let manager: CLLocationManager
    
    @Published var location: CLLocationCoordinate2D?
    @Published var locationStatus: CLAuthorizationStatus = .notDetermined
    
    var isAuthorized: Bool {
        Self.allowsLocation(locationStatus)
    }
    
    override init() {
        self.manager = CLLocationManager()
        super.init()
        self.manager.delegate = self
        // Finding nearby gages doesn't need more than this.
        self.manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
        self.manager.distanceFilter = 500
        self.locationStatus = self.manager.authorizationStatus
        if isAuthorized {
            self.manager.startUpdatingLocation()
        }
    }
    
    deinit {
        self.manager.stopUpdatingLocation()
    }
    
    /// Asks for permission if the person hasn't been asked yet. Call this when they do something that needs their location.
    func request() {
        if locationStatus == .notDetermined {
            manager.requestWhenInUseAuthorization()
        }
    }
    
    private static func allowsLocation(_ status: CLAuthorizationStatus) -> Bool {
        status == .authorizedWhenInUse || status == .authorizedAlways
    }
    
    func locationManager(
        _ manager: CLLocationManager,
        didUpdateLocations locations: [CLLocation]
    ) {
        guard let last = locations.last else { return }
        Task { @MainActor in
            self.location = last.coordinate
        }
    }
    
    func locationManager(
        _ manager: CLLocationManager,
        didFailWithError error: any Error
    ) {
        // Usually temporary, so keep the last known location.
        print("Location update failed: \(error.localizedDescription)")
    }
    
    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor in
            self.locationStatus = manager.authorizationStatus
            if Self.allowsLocation(manager.authorizationStatus) {
                manager.startUpdatingLocation()
            } else {
                manager.stopUpdatingLocation()
                self.location = nil
            }
        }
    }
}
