import Foundation

/// 修改版 WatermarkFilter 的整数几何规则，所有 watermark 节点共用。
enum WatermarkGeometry {
    struct Size: Codable, Equatable {
        var width: Int
        var height: Int

        func resized(height: Int) -> Size {
            let height = max(1, height)
            return Size(width: max(1, Int((Double(width) * Double(height) / Double(self.height)).rounded(.toNearestOrEven))), height: height)
        }
    }

    struct Rect: Codable, Equatable {
        var x: Int
        var y: Int
        var width: Int
        var height: Int
        init(x: Int, y: Int, size: Size) { self.x = x; self.y = y; width = size.width; height = size.height }
    }

    struct Input: Codable {
        var image: Size
        var left: Int
        var right: Int
        var top: Int
        var bottom: Int
        var middle: Int
        var delimiterWidth: Int
        var logoScale: Double
        var centerHeight: Int
        var alignLeft: Bool
        var blocks: [Size] // left_top, left_bottom, right_top, right_bottom
        var leftLogo: Size?
        var rightLogo: Size?
        var centerLogo: Size?
    }

    struct Output: Codable, Equatable {
        var canvas: Size
        var blocks: [Rect]
        var leftLogo: Rect?
        var rightLogo: Rect?
        var centerLogo: Rect?
        var delimiter: Rect?
    }

    // Python // 在负数时向下取整，不能直接用 Swift 的整数 /。
    private static func halfFloor(_ value: Int) -> Int { Int(floor(Double(value) / 2)) }

    static func resolve(_ input: Input) -> Output {
        let width = input.image.width + input.left + input.right
        let height = input.image.height + input.top + input.bottom
        let footerY = input.top + input.image.height
        var common = max(1, Int(Double(width) * 0.02)), middle = input.middle
        let delimiterWidth = max(1, input.delimiterWidth)
        var blocks = input.blocks
        let leftLogo = input.leftLogo?.resized(height: input.bottom)
        let centerLogo = input.centerLogo?.resized(height: input.centerHeight == 0 ? input.bottom : input.centerHeight)
        var elementHeight = max(blocks[0].height + blocks[1].height, blocks[2].height + blocks[3].height) + middle
        var rightLogo = input.rightLogo?.resized(height: Int(Double(elementHeight) * input.logoScale))
        let available = width - input.left - input.right - (leftLogo?.width ?? 0)
        let logoWidth = rightLogo.map { $0.width + 2 * common + delimiterWidth } ?? 0
        let needed = common + max(blocks[0].width, blocks[1].width) + common + logoWidth
            + max(blocks[2].width, blocks[3].width) + common
        if available > 0, needed > available {
            let fit = max(0.35, Double(available) / Double(needed))
            blocks = blocks.map { $0.resized(height: Int(Double($0.height) * fit)) }
            rightLogo = rightLogo.map { $0.resized(height: Int(Double($0.height) * fit)) }
            middle = max(1, Int(Double(middle) * fit))
            common = max(1, Int(Double(common) * fit))
            elementHeight = max(blocks[0].height + blocks[1].height, blocks[2].height + blocks[3].height) + middle
        }
        let margin = (input.bottom - elementHeight) / 2
        let leftX = input.left + (leftLogo?.width ?? 0) + common
        let ltY = height - margin - blocks[1].height - middle - blocks[0].height
        let lbY = height - margin - blocks[1].height
        var rtX = width - input.right - blocks[2].width - common
        var rbX = width - input.right - blocks[3].width - common
        if input.alignLeft { rtX = min(rtX, rbX); rbX = rtX }
        let positions = [Rect(x: leftX, y: ltY, size: blocks[0]), Rect(x: leftX, y: lbY, size: blocks[1]),
                         Rect(x: rtX, y: ltY + blocks[0].height - blocks[2].height, size: blocks[2]),
                         Rect(x: rbX, y: lbY + blocks[1].height - blocks[3].height, size: blocks[3])]
        let delimiterX = width - input.right - max(blocks[2].width, blocks[3].width) - 2 * common - delimiterWidth
        return Output(canvas: Size(width: width, height: height), blocks: positions,
            leftLogo: leftLogo.map { Rect(x: input.left, y: footerY, size: $0) },
            rightLogo: rightLogo.map { Rect(x: delimiterX - common - $0.width,
                y: footerY + margin + halfFloor(elementHeight - $0.height), size: $0) },
            centerLogo: centerLogo.map { Rect(x: halfFloor(width - $0.width),
                y: footerY + halfFloor(input.bottom - $0.height), size: $0) },
            delimiter: rightLogo.map { _ in Rect(x: delimiterX, y: Int(Double(footerY + margin) - Double(elementHeight) * 0.05),
                size: Size(width: delimiterWidth, height: max(1, Int(Double(elementHeight) * 1.1)))) })
    }
}
