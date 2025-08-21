//
//  Quadrilateral.swift
//  CardScannerSDK
//
//  Created by SinhLH.AVI on 11/8/25.
//

import Foundation
import UIKit

struct Quadrilateral {
    let topLeft: CGPoint
    let topRight: CGPoint
    let bottomRight: CGPoint
    let bottomLeft: CGPoint

    var boundingBox: CGRect {
        let xs = [topLeft.x, topRight.x, bottomRight.x, bottomLeft.x]
        let ys = [topLeft.y, topRight.y, bottomRight.y, bottomLeft.y]
        guard let xMin = xs.min(),
              let yMin = ys.min(),
              let xMax = ys.max(),
              let yMax = ys.max() else {
            fatalError("cannot calculate bounding box")
        }
        let width = xMax - xMin
        let height = yMax - yMin
        
        let rect = CGRect(x: xMin, y: yMin, width: width, height: height)
//        debugPrint("xs: ", xs)
//        debugPrint("ys: ", ys)
//        debugPrint("boundingBox: ", rect)
        return rect
    }

    var path: UIBezierPath {
        let p = UIBezierPath()
        p.move(to: topLeft)
        p.addLine(to: topRight)
        p.addLine(to: bottomRight)
        p.addLine(to: bottomLeft)
        p.close()
        return p
    }
}

extension CGRect {
    var area: CGFloat { return width * height }
    func iou(with other: CGRect) -> CGFloat {
        let inter = self.intersection(other)
        if inter.isNull { return 0 }
        let interArea = inter.area
        let union = self.area + other.area - interArea
        return union == 0 ? 0 : interArea / union
    }
}
