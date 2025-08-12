//
//  IDCameraDemoView.swift
//  CardScannerSDK
//
//  Created by SinhLH.AVI on 12/8/25.
//

import SwiftUI

struct IDCameraDemoView: View {
    @State private var status = "Align your ID inside the guide"

    var body: some View {
        ZStack {
            CameraView { quad, stable in
                if let _ = quad {
                    status = stable ? "Stable — ready" : "Detected — align more"
                } else {
                    status = "No ID detected"
                }
            }
            VStack {
                Spacer()
                Text(status)
                    .padding(12)
                    .background(.ultraThinMaterial)
                    .cornerRadius(10)
                    .padding()
            }
        }
        .edgesIgnoringSafeArea(.all)
    }
}
