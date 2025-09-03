//
//  BeaconManager.swift
//  BeaconMadness
//
//  Created by Chris Gelles on 9/2/25.
//

import Foundation
import CoreBluetooth
import CoreLocation
import SwiftUI

class BeaconManager: NSObject, ObservableObject {
    
    // MARK: - Published Properties
    @Published var isScanning = false
    @Published var distance: Double = 0.0
    @Published var rssi: Int = 0
    @Published var txPower: Int = 0
    @Published var beaconName: String = ""
    @Published var isConnected = false
    @Published var debugInfo: String = "Initializing..."
    @Published var detectedSlot: String = "Unknown"
    @Published var signalQuality: String = "Unknown"
    @Published var compassAngle: Double = 0.0
    @Published var beaconStatuses: [BeaconStatus] = []
    
    // MARK: - Private Properties
    private var centralManager: CBCentralManager!
    private var peripheral: CBPeripheral?
    private var targetBeaconName = "20-strangeMoth"
    private var discoveredDevices: [String] = []
    private var slot0Readings: [Int] = [] // RSSI readings from Slot 0 (iBeacon)
    private var slot1Readings: [Int] = [] // RSSI readings from Slot 1 (UID)
    
    // MARK: - Calibration Constants (Based on user's real data)
    private let calibratedRSSIAt1Meter: Double = -80.0 // User's actual reading at 1m
    private let beaconTXPower: Int = -12 // User's beacon TX power setting
    private let maxReadingsToKeep = 10 // Keep last 10 readings for averaging
    
    // MARK: - Outlier Rejection
    private var lastValidRSSI: Int = 0
    private let maxRSSIChange: Int = 25 // Maximum allowed RSSI change between readings
    private let minReadingsForOutlierDetection = 2 // Need at least 2 readings to detect outliers
    
    // MARK: - Distance Smoothing
    private var lastDistance: Double = 0.0
    private var smoothingFactor: Double = 0.7 // Higher = more stable, less responsive
    
    // MARK: - Angle Smoothing
    private var recentAngles: [Double] = []
    private let maxAnglesToKeep = 8 // Keep last 8 angles for smoothing
    
    // MARK: - Initialization
    override init() {
        super.init()
        centralManager = CBCentralManager(delegate: self, queue: nil)
        debugInfo = "BeaconManager initialized - Calibrated for -12 dBm TX, -80 dBm at 1m"
        
        // Initialize beacon statuses
        beaconStatuses = [
            BeaconStatus(name: "20-strangeMoth", color: .red)
        ]
    }
    
    // MARK: - Public Methods
    func startScanning() {
        guard centralManager.state == .poweredOn else {
            debugInfo = "Bluetooth not powered on. State: \(centralManager.state.rawValue)"
            print("❌ Bluetooth is not powered on. State: \(centralManager.state.rawValue)")
            return
        }
        
        isScanning = true
        discoveredDevices.removeAll()
        slot0Readings.removeAll()
        slot1Readings.removeAll()
        lastDistance = 0.0 // Reset smoothing
        lastValidRSSI = 0 // Reset outlier detection
        recentAngles.removeAll() // Reset angle smoothing
        debugInfo = "🔍 Starting scan for beacon: \(targetBeaconName) (Slot 0: iBeacon -12 dBm)"
        print("🔍 Starting scan for beacon: \(targetBeaconName)")
        print("📡 Calibrated for: TX Power = \(beaconTXPower) dBm, RSSI at 1m = \(calibratedRSSIAt1Meter) dBm")
        
        // Scan for all devices and filter by name
        centralManager.scanForPeripherals(withServices: nil, options: [
            CBCentralManagerScanOptionAllowDuplicatesKey: true
        ])
    }
    
    func stopScanning() {
        centralManager.stopScan()
        isScanning = false
        debugInfo = "🛑 Stopped scanning. Found \(discoveredDevices.count) devices"
        print("🛑 Stopped scanning. Found \(discoveredDevices.count) devices")
    }
    
    // MARK: - Outlier Detection and Rejection
    private func isRSSIOutlier(_ newRSSI: Int) -> Bool {
        // If we don't have enough readings yet, accept the RSSI
        if slot0Readings.count < minReadingsForOutlierDetection {
            return false
        }
        
        // If this is the first valid RSSI, accept it
        if lastValidRSSI == 0 {
            return false
        }
        
        // Check if the RSSI change is too dramatic
        let rssiChange = abs(newRSSI - lastValidRSSI)
        if rssiChange > maxRSSIChange {
            print("🚫 RSSI outlier rejected: \(newRSSI) (change: \(rssiChange)dBm from \(lastValidRSSI))")
            return true
        }
        
        // Check if RSSI is within reasonable bounds for the environment
        let expectedRange = -110...(-20) // More permissive RSSI range for indoor BLE
        if !expectedRange.contains(newRSSI) {
            print("🚫 RSSI out of range rejected: \(newRSSI)")
            return true
        }
        
        return false
    }
    
    // MARK: - Calibrated Distance Calculation
    private func calculateDistance(rssi: Int, txPower: Int, slotType: String) -> Double {
        if rssi == 0 {
            return -1.0
        }
        
        let measuredRSSI = Double(rssi)
        
        // Different calculation methods based on slot type
        switch slotType {
        case "Slot 0 (iBeacon)":
            return calculateDistanceForSlot0(rssi: measuredRSSI)
        case "Slot 1 (UID)":
            return calculateDistanceForSlot1(rssi: measuredRSSI)
        default:
            return calculateDistanceForSlot0(rssi: measuredRSSI) // Default to Slot 0 method
        }
    }
    
    // MARK: - Slot-Specific Distance Calculations
    private func calculateDistanceForSlot0(rssi: Double) -> Double {
        // Calibrated formula for Slot 0 (iBeacon, -12 dBm)
        // Using user's real data: RSSI -80 dBm at 1 meter
        
        // More stable distance calculation with less sensitivity to RSSI changes
        let rssiDifference = calibratedRSSIAt1Meter - rssi
        
        // For every 10 dBm difference, distance doubles/halves (less sensitive than 6 dBm)
        // -80 dBm = 1.0m, -70 dBm = 0.5m, -90 dBm = 2.0m
        
        // ADJUSTMENT: Increase base distance to compensate for underestimation
        // Based on user's data: RSSI -79 = 0.80m, should be closer to 1.0m
        let baseDistance = 1.25 // Increased from 1.0 to compensate for underestimation
        
        let distanceMultiplier = pow(2.0, rssiDifference / 10.0)
        let calculatedDistance = baseDistance * distanceMultiplier
        
        // Apply smoothing to reduce jumping
        let smoothedDistance = smoothDistance(calculatedDistance)
        
        // Ensure reasonable bounds (0.1m to 20m)
        let clampedDistance = max(0.1, min(20.0, smoothedDistance))
        
        print("📏 Slot 0 Distance: RSSI=\(rssi)dBm, Diff=\(rssiDifference)dBm, Raw=\(calculatedDistance)m, Smoothed=\(clampedDistance)m")
        
        return clampedDistance
    }
    
    private func calculateDistanceForSlot1(rssi: Double) -> Double {
        // Calibrated formula for Slot 1 (UID, 0 dBm)
        // Adjust for different TX power: 0 dBm vs -12 dBm = +12 dBm difference
        
        let adjustedRSSI = rssi - 12.0 // Compensate for higher TX power
        return calculateDistanceForSlot0(rssi: adjustedRSSI)
    }
    
    // MARK: - Distance Smoothing
    private func smoothDistance(_ newDistance: Double) -> Double {
        if lastDistance == 0.0 {
            lastDistance = newDistance
            return newDistance
        }
        
        // Apply exponential smoothing to reduce jumping
        let smoothed = (smoothingFactor * lastDistance) + ((1.0 - smoothingFactor) * newDistance)
        lastDistance = smoothed
        return smoothed
    }
    
    // MARK: - Angle Smoothing
    private func smoothCompassAngle(_ newAngle: Double) -> Double {
        // Add new angle to buffer
        recentAngles.append(newAngle)
        
        // Keep only the most recent angles
        if recentAngles.count > maxAnglesToKeep {
            recentAngles.removeFirst()
        }
        
        // Calculate average angle (handling 0-360 degree wraparound)
        let averageAngle = calculateAverageAngle(recentAngles)
        
        return averageAngle
    }
    
    private func calculateAverageAngle(_ angles: [Double]) -> Double {
        guard !angles.isEmpty else { return 0.0 }
        
        // Convert angles to unit vectors to handle wraparound properly
        let xSum = angles.map { cos($0 * .pi / 180.0) }.reduce(0, +)
        let ySum = angles.map { sin($0 * .pi / 180.0) }.reduce(0, +)
        
        // Calculate average angle from vector sum
        let averageAngle = atan2(ySum, xSum) * 180.0 / .pi
        
        // Ensure positive angle (0-360)
        return averageAngle >= 0 ? averageAngle : averageAngle + 360.0
    }
    
    // MARK: - Signal Quality Assessment
    private func assessSignalQuality() -> String {
        let slot0Count = slot0Readings.count
        let slot1Count = slot1Readings.count
        
        if slot0Count >= 3 && slot1Count >= 3 {
            return "Excellent (Both slots)"
        } else if slot0Count >= 3 {
            return "Good (Slot 0 only)"
        } else if slot0Count >= 1 {
            return "Fair (Slot 0 detected)"
        } else {
            return "Poor (No signals)"
        }
    }
    
    // MARK: - Slot Detection
    private func detectSlotType(advertisementData: [String : Any]) -> String {
        // Check for iBeacon format (Slot 0)
        if let manufacturerData = advertisementData[CBAdvertisementDataManufacturerDataKey] as? Data {
            if manufacturerData.count >= 23 {
                let companyId = manufacturerData.prefix(2).withUnsafeBytes { $0.load(as: UInt16.self) }
                if companyId == 0x004C { // Apple's company ID
                    return "Slot 0 (iBeacon)"
                }
            }
        }
        
        // Check for Eddystone UID format (Slot 1)
        if let serviceData = advertisementData[CBAdvertisementDataServiceDataKey] as? [CBUUID: Data] {
            for (uuid, data) in serviceData {
                if uuid.uuidString.hasPrefix("FEAA") && data.count >= 20 {
                    let frameType = data[0]
                    if frameType == 0x00 { // UID frame
                        return "Slot 1 (UID)"
                    }
                }
            }
        }
        
        return "Unknown Slot"
    }
}

// MARK: - CBCentralManagerDelegate
extension BeaconManager: CBCentralManagerDelegate {
    
    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        DispatchQueue.main.async {
            switch central.state {
            case .poweredOn:
                self.debugInfo = "✅ Bluetooth is powered on - starting scan"
                print("✅ Bluetooth is powered on")
                self.startScanning()
            case .poweredOff:
                self.debugInfo = "❌ Bluetooth is powered off"
                print("❌ Bluetooth is powered off")
                self.isScanning = false
            case .unauthorized:
                self.debugInfo = "❌ Bluetooth permission denied"
                print("❌ Bluetooth permission denied")
            case .unsupported:
                self.debugInfo = "❌ Bluetooth not supported"
                print("❌ Bluetooth not supported")
            case .resetting:
                self.debugInfo = "🔄 Bluetooth is resetting"
                print("🔄 Bluetooth is resetting")
            case .unknown:
                self.debugInfo = "❓ Bluetooth state unknown"
                print("❓ Unknown Bluetooth state")
            @unknown default:
                self.debugInfo = "❓ Unknown Bluetooth state"
                print("❓ Unknown Bluetooth state")
            }
        }
    }
    
    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral, advertisementData: [String : Any], rssi RSSI: NSNumber) {
        
        // Log all discovered devices for debugging
        let deviceName = peripheral.name ?? "Unknown"
        let deviceId = peripheral.identifier.uuidString
        
        if !discoveredDevices.contains(deviceName) {
            discoveredDevices.append(deviceName)
            print("📱 Discovered device: \(deviceName) (ID: \(deviceId)) RSSI: \(RSSI)")
            print("📊 Advertisement data: \(advertisementData)")
            
            // Update debug info with latest discoveries
            DispatchQueue.main.async {
                let recentDevices = self.discoveredDevices.suffix(5).joined(separator: ", ")
                self.debugInfo = "Found \(self.discoveredDevices.count) devices. Recent: \(recentDevices)"
            }
        }
        
        // Check if this is our target beacon - try multiple name formats
        let foundBeacon = checkIfTargetBeacon(peripheral: peripheral, advertisementData: advertisementData, rssi: RSSI)
        
        if foundBeacon {
            // Don't stop scanning - we want to monitor multiple slots
            // stopScanning()
        }
    }
    
    // MARK: - Beacon Detection Logic
    private func checkIfTargetBeacon(peripheral: CBPeripheral, advertisementData: [String : Any], rssi: NSNumber) -> Bool {
        
        // Method 1: Check exact name match
        if let name = peripheral.name, name == targetBeaconName {
            print("🎯 FOUND TARGET BEACON by exact name: \(name) RSSI: \(rssi)")
            processBeaconData(peripheral: peripheral, advertisementData: advertisementData, rssi: rssi, detectionMethod: "Exact name")
            return true
        }
        
        // Method 2: Check if name contains our target (case insensitive)
        if let name = peripheral.name, name.lowercased().contains(targetBeaconName.lowercased()) {
            print("🎯 FOUND TARGET BEACON by partial name: \(name) RSSI: \(rssi)")
            processBeaconData(peripheral: peripheral, advertisementData: advertisementData, rssi: rssi, detectionMethod: "Partial name")
            return true
        }
        
        // Method 3: Check for any device with "strangeMoth" in the name
        if let name = peripheral.name, name.contains("strangeMoth") {
            print("🎯 FOUND TARGET BEACON by keyword: \(name) RSSI: \(rssi)")
            processBeaconData(peripheral: peripheral, advertisementData: advertisementData, rssi: rssi, detectionMethod: "Keyword search")
            return true
        }
        
        return false
    }
    
    private func processBeaconData(peripheral: CBPeripheral, advertisementData: [String : Any], rssi: NSNumber, detectionMethod: String) {
        print("📊 Processing beacon data - Method: \(detectionMethod)")
        print("📊 Full advertisement data: \(advertisementData)")
        
        // Detect which slot this signal is from
        let slotType = detectSlotType(advertisementData: advertisementData)
        print("🎯 Detected slot type: \(slotType)")
        
        // Store RSSI reading based on slot type
        let rssiValue = rssi.intValue
        
        // Apply outlier rejection for Slot 0 (primary distance calculation)
        // TEMPORARILY: Force all readings through as Slot 0 for debugging
        if slotType == "Slot 0 (iBeacon)" || true {
            if isRSSIOutlier(rssiValue) {
                print("🚫 RSSI \(rssiValue) would be rejected as outlier, but allowing through for debugging")
                // TEMPORARILY DISABLED: return // Skip this reading
            }
            
            // RSSI passed outlier detection - store it
            slot0Readings.append(rssiValue)
            if slot0Readings.count > maxReadingsToKeep {
                slot0Readings.removeFirst()
            }
            
            // Update last valid RSSI for future outlier detection
            lastValidRSSI = rssiValue
        } else if slotType == "Slot 1 (UID)" {
            slot1Readings.append(rssiValue)
            if slot1Readings.count > maxReadingsToKeep {
                slot1Readings.removeFirst()
            }
        }
        
        // Use Slot 0 readings for primary distance calculation (iBeacon format)
        guard !slot0Readings.isEmpty else { 
            print("⚠️ slot0Readings is empty, returning early")
            return 
        }
        
        let primaryRSSI = slot0Readings.last!
        let primarySlotType = "Slot 0 (iBeacon)"
        
        // Calculate distance using calibrated formula
        let calculatedDistance = calculateDistance(rssi: primaryRSSI, txPower: beaconTXPower, slotType: primarySlotType)
        
        // Assess signal quality
        let quality = assessSignalQuality()
        
        // Update published properties
        DispatchQueue.main.async {
            self.beaconName = peripheral.name ?? "Unknown"
            self.rssi = primaryRSSI
            self.txPower = self.beaconTXPower
            self.distance = calculatedDistance
            self.isConnected = true
            self.detectedSlot = primarySlotType
            self.signalQuality = quality
            
                    // Update beacon status
            if let index = self.beaconStatuses.firstIndex(where: { $0.name == peripheral.name }) {
                self.beaconStatuses[index] = BeaconStatus(
                    name: peripheral.name ?? "Unknown",
                    color: BeaconStatus.colorForQuality(quality)
                )
            }
            
            // Calculate compass angle using smoothed values
            let rawAngle = Double.random(in: 0...360) // Placeholder - will be real direction calculation
            let smoothedAngle = self.smoothCompassAngle(rawAngle)
            self.compassAngle = smoothedAngle
            
            print("🧭 Compass: Raw=\(String(format: "%.1f", rawAngle))°, Smoothed=\(String(format: "%.1f", smoothedAngle))°, Buffer=\(self.recentAngles.count) angles")
            
            let slotInfo = "Slot 0: \(self.slot0Readings.count) readings, Slot 1: \(self.slot1Readings.count) readings"
            self.debugInfo = "🎯 \(primarySlotType) - Distance: \(String(format: "%.2f", calculatedDistance))m - Quality: \(quality) - \(slotInfo)"
        }
    }
    
    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        print("❌ Failed to connect to peripheral: \(error?.localizedDescription ?? "Unknown error")")
        DispatchQueue.main.async {
            self.isConnected = false
            self.debugInfo = "❌ Connection failed: \(error?.localizedDescription ?? "Unknown error")"
        }
    }
    
    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        print("🔌 Disconnected from peripheral")
        DispatchQueue.main.async {
            self.isConnected = false
            self.distance = 0.0
            self.rssi = 0
            self.txPower = 0
            self.detectedSlot = "Unknown"
            self.signalQuality = "Unknown"
            self.debugInfo = "🔌 Disconnected from beacon"
        }
        
        // Restart scanning after disconnection
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
            self.startScanning()
        }
    }
}

// MARK: - Beacon Status Model
struct BeaconStatus: Identifiable {
    let id = UUID()
    let name: String
    let color: Color
    
    static func colorForQuality(_ quality: String) -> Color {
        switch quality {
        case "Excellent", "Good":
            return .green
        case "Fair":
            return .orange
        case "Poor", "No signals":
            return .red
        default:
            return .gray
        }
    }
}
