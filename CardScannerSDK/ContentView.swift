//
//  ContentView.swift
//  CardScannerSDK
//
//  Created by SinhLH.AVI on 11/8/25.
//

import SwiftUI

struct ContentView: View {
    var body: some View {
        ZStack {
            Image(systemName: "globe")
                .imageScale(.large)
                .foregroundStyle(.tint)
            Text("Hello, world!")
        }
        .padding()
    }
}

import SwiftUI

struct WindingRuleDemo: View {
    var body: some View {
        VStack(spacing: 24) {
            VStack {
                Text("Nonzero (eoFill: false)")
                WindingShape()
                    .fill(Color.blue, style: FillStyle(eoFill: false)) // nonzero rule
                    .frame(width: 200, height: 200)
                    .border(Color.gray)
            }

            VStack {
                Text("Even–Odd (eoFill: true)")
                WindingShape()
                    .fill(Color.blue, style: FillStyle(eoFill: true)) // even–odd rule
                    .frame(width: 200, height: 200)
                    .border(Color.gray)
            }
        }
        .padding()
    }
}

struct WindingShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        // Outer ellipse
        path.addEllipse(in: CGRect(
            x: rect.midX - 80,
            y: rect.midY - 80,
            width: 160,
            height: 160
        ))
        // Inner ellipse (same direction by default)
        path.addEllipse(in: CGRect(
            x: rect.midX - 40,
            y: rect.midY - 40,
            width: 80,
            height: 80
        ))
        return path
    }
}

#Preview {
    WindingRuleDemo()
}
