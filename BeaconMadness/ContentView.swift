//
//  ContentView.swift
//  BeaconMadness
//
//  Created by Chris Gelles on 9/2/25.
//

import SwiftUI

struct ContentView: View {
    @StateObject private var beaconManager = BeaconManager()
    
    var body: some View {
        ZStack {
            // Background
            Color.black
                .ignoresSafeArea()
            
            VStack(spacing: 20) {
                // Title
                Text("BeaconMadness")
                    .font(.largeTitle)
                    .fontWeight(.bold)
                    .foregroundColor(.white)
                
                // Status indicator
                HStack(spacing: 15) {
                    Circle()
                        .fill(beaconManager.isConnected ? Color.green : Color.red)
                        .frame(width: 12, height: 12)
                    
                    Text(beaconManager.isConnected ? "Connected" : "Searching...")
                        .foregroundColor(.white)
                        .font(.headline)
                }
                
                // Beacon Status Dots
                HStack(spacing: 15) {
                    ForEach(beaconManager.beaconStatuses, id: \.name) { status in
                        VStack(spacing: 5) {
                            Circle()
                                .fill(status.color)
                                .frame(width: 20, height: 20)
                                .overlay(
                                    Circle()
                                        .stroke(Color.white, lineWidth: 2)
                                        .opacity(0.3)
                                )
                            
                            Text(status.name)
                                .font(.caption2)
                                .foregroundColor(.white.opacity(0.8))
                                .lineLimit(1)
                        }
                    }
                }
                .padding(.horizontal)
                .padding(.vertical, 8)
                .background(Color.black.opacity(0.3))
                .cornerRadius(15)
                

                
                // Main distance circle
                ZStack {
                    // Outer ring
                    Circle()
                        .stroke(Color.blue, lineWidth: 8)
                        .frame(width: 250, height: 250)
                    
                    // Inner circle with distance
                    Circle()
                        .fill(Color.blue.opacity(0.2))
                        .frame(width: 200, height: 200)
                    
                    VStack(spacing: 10) {
                        if beaconManager.isConnected {
                            Text(String(format: "%.2f", beaconManager.distance))
                                .font(.system(size: 48, weight: .bold, design: .monospaced))
                                .foregroundColor(.white)
                        } else {
                            Text("0.00")
                                .font(.system(size: 48, weight: .bold, design: .monospaced))
                                .foregroundColor(.white.opacity(0.5))
                        }
                        
                        Text("m")
                            .font(.title2)
                            .foregroundColor(.white.opacity(0.8))
                    }
                    
                    // Compass Needle Triangle
                    if beaconManager.isConnected {
                        Triangle()
                            .fill(Color.red)
                            .frame(width: 30, height: 15)
                            .offset(y: -110)  // Move triangle 60 points up from center
                            .rotationEffect(.degrees(beaconManager.compassAngle))
                            .animation(.easeInOut(duration: 1.2), value: beaconManager.compassAngle)
                    }
                }
                
                        // Beacon info
                        if beaconManager.isConnected {
                            VStack(spacing: 10) {
                                Text("Beacon: \(beaconManager.beaconName)")
                                    .font(.headline)
                                    .foregroundColor(.white)
                                
                                Text("RSSI: \(beaconManager.rssi) • TX: \(beaconManager.txPower) dBm")
                                    .font(.caption)
                                    .foregroundColor(.white.opacity(0.7))
                            }
                            .padding()
                            .background(Color.white.opacity(0.1))
                            .cornerRadius(15)
                        }
                
                // Manual refresh button
                Button(action: {
                    beaconManager.startScanning()
                }) {
                    Text("Refresh Scan")
                        .font(.headline)
                        .foregroundColor(.white)
                        .padding()
                        .background(Color.blue)
                        .cornerRadius(10)
                }
                .padding(.top)
                
                Spacer()
            }
            .padding()
        }
        .onAppear {
            // Start scanning when view appears
            beaconManager.startScanning()
        }
        .onDisappear {
            // Stop scanning when view disappears
            beaconManager.stopScanning()
        }
    }
}

#Preview {
    ContentView()
}

// MARK: - Custom Shapes
struct Triangle: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.midX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}
