//
//  IDCameraDemoView.swift
//  CardScannerSDK
//
//  Created by SinhLH.AVI on 12/8/25.
//

import SwiftUI

struct IDCameraDemoView: View {
    @State private var status = "Align your ID inside the guide"
    @State private var isShowingDetailView = false
    @State private var image: UIImage?

    var body: some View {
        NavigationStack {
            content
                .edgesIgnoringSafeArea(.all)
            NavigationLink(destination: CaptureImage(image: $image), isActive: $isShowingDetailView) { EmptyView() }
        }
    }
    
    private var content: some View {
        ZStack {
            CameraView { quad, stable in
                if let _ = quad {
                    status = stable ? "Stable — ready" : "Detected — align more"
                } else {
                    status = "No ID detected"
                }
            } onCaptured: { image in
                self.image = image
                isShowingDetailView = true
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
    }
}

struct CaptureImage: View {
    @Binding var image: UIImage?
    
    var body: some View {
        Image(uiImage: image ?? UIImage())
            .resizable()
            .frame(width: 108*2, height: 172*2)
            .rotation3DEffect(.degrees(180), axis: (0, 1, 0))
            .rotationEffect(.degrees(-90))
    }
}
