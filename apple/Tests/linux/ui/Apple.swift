// Stand-ins for Apple's frameworks: names and types only, so that the app can be compiled without a Mac (check.sh). Nothing in
// here does anything. Only what the app uses is here; what's missing is added when the app begins to use it.
@_exported import Dispatch
@_exported import Foundation
@_exported import FoundationNetworking

public func nothing<T>() -> T { fatalError() }

// MARK: - Combine

public protocol Publisher<Output, Failure> { associatedtype Output; associatedtype Failure: Error }
public struct AnyPublisher<Output, Failure: Error>: Publisher {}
public final class AnyCancellable: Hashable { public init() {}; public func cancel() {}; public static func == (a: AnyCancellable, b: AnyCancellable) -> Bool { a === b }; public func hash(into h: inout Hasher) {}; public func store(in s: inout Set<AnyCancellable>) {} }
extension Publisher {
    public func sink(receiveValue: @escaping (Output) -> Void) -> AnyCancellable where Failure == Never { nothing() }
    public func receive<S>(on s: S) -> AnyPublisher<Output, Failure> { nothing() }
    public func map<T>(_ f: @escaping (Output) -> T) -> AnyPublisher<T, Failure> { nothing() }
    public func removeDuplicates() -> AnyPublisher<Output, Failure> where Output: Equatable { nothing() }
    public func dropFirst(_ n: Int = 1) -> AnyPublisher<Output, Failure> { nothing() }
    public func eraseToAnyPublisher() -> AnyPublisher<Output, Failure> { nothing() }
}
public final class ObservableObjectPublisher: Publisher { public typealias Output = Void; public typealias Failure = Never; public init() {}; public func send() {} }
public final class PassthroughSubject<Output, Failure: Error>: Publisher { public init() {}; public func send(_ o: Output) {} }
public protocol ObservableObject: AnyObject { associatedtype ObjectWillChangePublisher: Publisher = ObservableObjectPublisher where ObjectWillChangePublisher.Failure == Never; var objectWillChange: ObjectWillChangePublisher { get } }
extension ObservableObject where ObjectWillChangePublisher == ObservableObjectPublisher { public var objectWillChange: ObservableObjectPublisher { nothing() } }
@propertyWrapper public struct Published<Value> {
    public init(wrappedValue: Value) { self.wrappedValue = wrappedValue }
    public init(initialValue: Value) { wrappedValue = initialValue }
    public var wrappedValue: Value
    public var projectedValue: AnyPublisher<Value, Never> { nothing() }
}
extension NotificationCenter { public func publisher(for n: Notification.Name, object: AnyObject? = nil) -> AnyPublisher<Notification, Never> { nothing() } }

// MARK: - SwiftUI: what everything is made of

@MainActor @preconcurrency public protocol View { associatedtype Body: View; @ViewBuilder @MainActor @preconcurrency var body: Body { get } }
extension Never: View { public var body: Never { fatalError() } }
public protocol Plain: View where Body == Never {}
extension Plain { public var body: Never { nothing() } }
extension Optional: View where Wrapped: View { public var body: Never { fatalError() } }
public struct EmptyView: Plain { public init() {} }
public struct AnyView: Plain { public init<V: View>(_ v: V) {}; public init<V: View>(erasing v: V) {} }
public struct TupleView<T>: Plain {}
public struct Either<A: View, B: View>: Plain {}
@resultBuilder public enum ViewBuilder {
    public static func buildExpression<C: View>(_ c: C) -> C { c }
    public static func buildBlock() -> EmptyView { EmptyView() }
    public static func buildBlock<C: View>(_ c: C) -> C { c }
    public static func buildBlock<each C: View>(_ c: repeat each C) -> TupleView<(repeat each C)> { nothing() }
    public static func buildIf<C: View>(_ c: C?) -> C? { c }
    public static func buildEither<A: View, B: View>(first: A) -> Either<A, B> { nothing() }
    public static func buildEither<A: View, B: View>(second: B) -> Either<A, B> { nothing() }
    public static func buildLimitedAvailability<C: View>(_ c: C) -> AnyView { nothing() }
}

public protocol DynamicProperty {}
@propertyWrapper public struct State<V>: DynamicProperty {
    public init(wrappedValue: V) {}; public init(initialValue: V) {}
    public var wrappedValue: V { get { nothing() } nonmutating set {} }
    public var projectedValue: Binding<V> { nothing() }
}
extension State where V: ExpressibleByNilLiteral { public init() {} }
@propertyWrapper @dynamicMemberLookup public struct Binding<V>: DynamicProperty {
    public init(get: @escaping () -> V, set: @escaping (V) -> Void) {}
    public init(projectedValue: Binding<V>) {}
    public static func constant(_ v: V) -> Binding<V> { nothing() }
    public var wrappedValue: V { get { nothing() } nonmutating set {} }
    public var projectedValue: Binding<V> { self }
    public subscript<S>(dynamicMember k: WritableKeyPath<V, S>) -> Binding<S> { nothing() }
    public func animation(_ a: Animation? = .default) -> Binding<V> { self }
}
@propertyWrapper public struct Environment<V>: DynamicProperty { public init(_ k: KeyPath<EnvironmentValues, V>) {}; public var wrappedValue: V { nothing() } }
@dynamicMemberLookup public struct ObjectBindings<O: ObservableObject> { public subscript<S>(dynamicMember k: ReferenceWritableKeyPath<O, S>) -> Binding<S> { nothing() } }
@MainActor @propertyWrapper public struct EnvironmentObject<O: ObservableObject>: DynamicProperty { public nonisolated init() {}; public var wrappedValue: O { nothing() }; public var projectedValue: ObjectBindings<O> { nothing() } }
@MainActor @propertyWrapper public struct ObservedObject<O: ObservableObject>: DynamicProperty { public nonisolated init(wrappedValue: O) {}; public nonisolated init(initialValue: O) {}; public var wrappedValue: O { get { nothing() } set {} }; public var projectedValue: ObjectBindings<O> { nothing() } }
@MainActor @propertyWrapper public struct StateObject<O: ObservableObject>: DynamicProperty { public nonisolated init(wrappedValue: @autoclosure @escaping () -> O) {}; public var wrappedValue: O { nothing() }; public var projectedValue: ObjectBindings<O> { nothing() } }
@propertyWrapper public struct Namespace: DynamicProperty { public struct ID: Hashable {}; public init() {}; public var wrappedValue: ID { nothing() } }
@propertyWrapper public struct FocusState<V: Hashable>: DynamicProperty {
    @propertyWrapper public struct Binding { public init() {}; public var wrappedValue: V { get { nothing() } nonmutating set {} }; public var projectedValue: Binding { self } }
    public init() where V == Bool {}; public init<T>() where V == T? {}
    public var wrappedValue: V { get { nothing() } nonmutating set {} }
    public var projectedValue: Binding { nothing() }
}
@propertyWrapper public struct AppStorage<V>: DynamicProperty { public init(wrappedValue: V, _ k: String, store: UserDefaults? = nil) {}; public var wrappedValue: V { get { nothing() } nonmutating set {} }; public var projectedValue: Binding<V> { nothing() } }
@propertyWrapper public struct GestureState<V>: DynamicProperty { public init(wrappedValue: V) {}; public var wrappedValue: V { nothing() }; public var projectedValue: GestureState<V> { self } }

public protocol EnvironmentKey { associatedtype Value; static var defaultValue: Value { get } }
public struct DismissAction { public func callAsFunction() {} }
public struct OpenURLAction { public func callAsFunction(_ u: URL) {}; public func callAsFunction(_ u: URL, completion: @escaping (Bool) -> Void) {} }
public enum UserInterfaceSizeClass { case compact, regular }
public enum ScenePhase { case active, inactive, background }
public enum ColorScheme { case light, dark }
public enum LayoutDirection { case leftToRight, rightToLeft }
public struct EnvironmentValues {
    public init() {}
    public subscript<K: EnvironmentKey>(key: K.Type) -> K.Value { get { nothing() } set {} }
    public var verticalSizeClass: UserInterfaceSizeClass? { get { nothing() } set {} }
    public var horizontalSizeClass: UserInterfaceSizeClass? { get { nothing() } set {} }
    public var dismiss: DismissAction { nothing() }
    public var openURL: OpenURLAction { get { nothing() } set {} }
    public var isFocused: Bool { nothing() }
    public var isEnabled: Bool { get { nothing() } set {} }
    public var scenePhase: ScenePhase { get { nothing() } set {} }
    public var displayScale: CGFloat { get { nothing() } set {} }
    public var colorScheme: ColorScheme { get { nothing() } set {} }
    public var layoutDirection: LayoutDirection { get { nothing() } set {} }
    public var accessibilityReduceMotion: Bool { nothing() }
    public var accessibilityReduceTransparency: Bool { nothing() }
    public var dynamicTypeSize: DynamicTypeSize { get { nothing() } set {} }
}
public enum DynamicTypeSize: Comparable { case xSmall, small, medium, large, xLarge, xxLarge, xxxLarge, accessibility1, accessibility2 }

// MARK: places and sizes

public struct UnitPoint: Hashable {
    public var x: CGFloat = 0; public var y: CGFloat = 0
    public init(x: CGFloat, y: CGFloat) {}; public init() {}
    public static let zero = UnitPoint(), center = UnitPoint(), leading = UnitPoint(), trailing = UnitPoint(), top = UnitPoint(), bottom = UnitPoint(), topLeading = UnitPoint(), topTrailing = UnitPoint(), bottomLeading = UnitPoint(), bottomTrailing = UnitPoint()
}
public struct HorizontalAlignment: Equatable { public static let leading = HorizontalAlignment(), center = HorizontalAlignment(), trailing = HorizontalAlignment() }
public struct VerticalAlignment: Equatable { public static let top = VerticalAlignment(), center = VerticalAlignment(), bottom = VerticalAlignment(), firstTextBaseline = VerticalAlignment(), lastTextBaseline = VerticalAlignment() }
public struct Alignment: Equatable {
    public init() {}; public init(horizontal: HorizontalAlignment, vertical: VerticalAlignment) {}
    public static let center = Alignment(), leading = Alignment(), trailing = Alignment(), top = Alignment(), bottom = Alignment(), topLeading = Alignment(), topTrailing = Alignment(), bottomLeading = Alignment(), bottomTrailing = Alignment()
}
public enum TextAlignment { case leading, center, trailing }
public enum Edge: Int8, CaseIterable {
    case top, leading, bottom, trailing
    public struct Set: OptionSet { public let rawValue: Int8; public init(rawValue: Int8) { self.rawValue = rawValue }; public static let top = Set(rawValue: 1), leading = Set(rawValue: 2), bottom = Set(rawValue: 4), trailing = Set(rawValue: 8), all = Set(rawValue: 15), horizontal = Set(rawValue: 10), vertical = Set(rawValue: 5) }
}
public enum HorizontalEdge { case leading, trailing; public struct Set: OptionSet { public let rawValue: Int8; public init(rawValue: Int8) { self.rawValue = rawValue }; public static let all = Set(rawValue: 3) } }
public enum VerticalEdge { case top, bottom }
public struct EdgeInsets: Equatable { public var top: CGFloat = 0, leading: CGFloat = 0, bottom: CGFloat = 0, trailing: CGFloat = 0; public init() {}; public init(top: CGFloat, leading: CGFloat, bottom: CGFloat, trailing: CGFloat) {} }
public enum Axis: Int8 { case horizontal, vertical; public struct Set: OptionSet { public let rawValue: Int8; public init(rawValue: Int8) { self.rawValue = rawValue }; public static let horizontal = Set(rawValue: 1), vertical = Set(rawValue: 2) } }
public struct Angle: Equatable, Comparable { public var degrees = 0.0, radians = 0.0; public init() {}; public init(degrees: Double) {}; public init(radians: Double) {}; public static func degrees(_ d: Double) -> Angle { Angle() }; public static func radians(_ d: Double) -> Angle { Angle() }; public static let zero = Angle(); public static func < (a: Angle, b: Angle) -> Bool { false } }
public struct ProposedViewSize { public var width: CGFloat?, height: CGFloat? }
public enum ContentMode { case fit, fill }
public struct SafeAreaRegions: OptionSet { public let rawValue: Int; public init(rawValue: Int) { self.rawValue = rawValue }; public static let all = SafeAreaRegions(rawValue: 7), container = SafeAreaRegions(rawValue: 1), keyboard = SafeAreaRegions(rawValue: 2) }
public enum CoordinateSpace { case global, local, named(AnyHashable) }
public struct GeometryProxy { public var size: CGSize { nothing() }; public var safeAreaInsets: EdgeInsets { nothing() }; public func frame(in s: CoordinateSpace) -> CGRect { nothing() } }

// MARK: colours

public protocol ShapeStyle {}
public struct Color: Plain, ShapeStyle, Hashable {
    public enum RGBColorSpace { case sRGB, displayP3 }
    public init(red: Double, green: Double, blue: Double, opacity: Double = 1) {}
    public init(_ s: RGBColorSpace = .sRGB, red: Double, green: Double, blue: Double, opacity: Double = 1) {}
    public init(white: Double, opacity: Double = 1) {}
    public init(hue: Double, saturation: Double, brightness: Double, opacity: Double = 1) {}
    public init(_ c: UIColor) {}; public init(uiColor: UIColor) {}; public init(_ name: String, bundle: Bundle? = nil) {}
    init() {}
    public func opacity(_ o: Double) -> Color { self }
    public static let white = Color(), black = Color(), clear = Color(), red = Color(), orange = Color(), yellow = Color(), green = Color(), blue = Color(), gray = Color(), primary = Color(), secondary = Color(), accentColor = Color(), purple = Color(), pink = Color()
}
extension ShapeStyle where Self == Color {
    public static var white: Color { nothing() }; public static var black: Color { nothing() }; public static var clear: Color { nothing() }; public static var red: Color { nothing() }; public static var orange: Color { nothing() }
    public static var yellow: Color { nothing() }; public static var green: Color { nothing() }; public static var blue: Color { nothing() }; public static var gray: Color { nothing() }
}
public struct HierarchicalShapeStyle: ShapeStyle { init() {} }
extension ShapeStyle where Self == HierarchicalShapeStyle { public static var primary: HierarchicalShapeStyle { nothing() }; public static var secondary: HierarchicalShapeStyle { nothing() }; public static var tertiary: HierarchicalShapeStyle { nothing() } }
public struct TintShapeStyle: ShapeStyle { public init() {} }
extension ShapeStyle where Self == TintShapeStyle { public static var tint: TintShapeStyle { nothing() } }
public struct Material: ShapeStyle { public static let ultraThinMaterial = Material(), thinMaterial = Material(), regularMaterial = Material(), thickMaterial = Material(), ultraThickMaterial = Material(), bar = Material() }
extension ShapeStyle where Self == Material { public static var ultraThinMaterial: Material { nothing() }; public static var thinMaterial: Material { nothing() }; public static var regularMaterial: Material { nothing() }; public static var bar: Material { nothing() } }
public struct AnyShapeStyle: ShapeStyle { public init<S: ShapeStyle>(_ s: S) {} }
extension ShapeStyle { public func opacity(_ o: Double) -> some ShapeStyle { self }; public func shadow(_ s: ShadowStyle) -> some ShapeStyle { self }; public func blendMode(_ m: BlendMode) -> some ShapeStyle { self } }
public struct ShadowStyle { public static func drop(color: Color = .black, radius: CGFloat, x: CGFloat = 0, y: CGFloat = 0) -> ShadowStyle { nothing() }; public static func inner(color: Color = .black, radius: CGFloat, x: CGFloat = 0, y: CGFloat = 0) -> ShadowStyle { nothing() } }
public struct Gradient: ShapeStyle, Hashable { public struct Stop: Hashable { public init(color: Color, location: CGFloat) {} }; public init(colors: [Color]) {}; public init(stops: [Stop]) {} }
public struct LinearGradient: Plain, ShapeStyle { public init(gradient: Gradient, startPoint: UnitPoint, endPoint: UnitPoint) {}; public init(colors: [Color], startPoint: UnitPoint, endPoint: UnitPoint) {}; public init(stops: [Gradient.Stop], startPoint: UnitPoint, endPoint: UnitPoint) {} }
public struct RadialGradient: Plain, ShapeStyle { public init(gradient: Gradient, center: UnitPoint, startRadius: CGFloat, endRadius: CGFloat) {}; public init(colors: [Color], center: UnitPoint, startRadius: CGFloat, endRadius: CGFloat) {}; public init(stops: [Gradient.Stop], center: UnitPoint, startRadius: CGFloat, endRadius: CGFloat) {} }
public struct EllipticalGradient: Plain, ShapeStyle { public init(colors: [Color], center: UnitPoint = .center, startRadiusFraction: CGFloat = 0, endRadiusFraction: CGFloat = 0.5) {}; public init(stops: [Gradient.Stop], center: UnitPoint = .center, startRadiusFraction: CGFloat = 0, endRadiusFraction: CGFloat = 0.5) {} }
public struct AngularGradient: Plain, ShapeStyle { public init(gradient: Gradient, center: UnitPoint, angle: Angle = .zero) {}; public init(colors: [Color], center: UnitPoint, startAngle: Angle, endAngle: Angle) {}; public init(stops: [Gradient.Stop], center: UnitPoint, startAngle: Angle, endAngle: Angle) {}; public init(colors: [Color], center: UnitPoint, angle: Angle = .zero) {} }
public enum BlendMode { case normal, multiply, screen, overlay, darken, lighten, colorDodge, colorBurn, softLight, hardLight, difference, exclusion, hue, saturation, color, luminosity, sourceAtop, destinationOver, destinationOut, plusDarker, plusLighter }

// MARK: shapes

public protocol Animatable { associatedtype AnimatableData = Never; var animatableData: AnimatableData { get set } }
extension Animatable where AnimatableData == Never { public var animatableData: Never { get { nothing() } set {} } }
public struct AnimatablePair<A, B> { public var first: A, second: B; public init(_ a: A, _ b: B) { first = a; second = b } }
public struct Path: Shape, Equatable {
    public init() {}; public init(_ f: (inout Path) -> Void) {}; public init(_ r: CGRect) {}; public init(ellipseIn r: CGRect) {}; public init(roundedRect r: CGRect, cornerRadius: CGFloat, style: RoundedCornerStyle = .continuous) {}; public init(_ p: CGPath) {}
    public func path(in r: CGRect) -> Path { self }
    public mutating func move(to p: CGPoint) {}; public mutating func addLine(to p: CGPoint) {}; public mutating func addLines(_ l: [CGPoint]) {}; public mutating func closeSubpath() {}
    public mutating func addQuadCurve(to p: CGPoint, control: CGPoint) {}; public mutating func addCurve(to p: CGPoint, control1: CGPoint, control2: CGPoint) {}
    public mutating func addArc(center: CGPoint, radius: CGFloat, startAngle: Angle, endAngle: Angle, clockwise: Bool) {}; public mutating func addRect(_ r: CGRect) {}; public mutating func addEllipse(in r: CGRect) {}
    public mutating func addRoundedRect(in r: CGRect, cornerSize: CGSize, style: RoundedCornerStyle = .continuous) {}; public mutating func addPath(_ p: Path) {}
    public var cgPath: CGPath { nothing() }; public var boundingRect: CGRect { nothing() }
}
public enum RoundedCornerStyle { case circular, continuous }
public struct FillStyle { public init(eoFill: Bool = false, antialiased: Bool = true) {} }
public enum CGLineCap { case butt, round, square }
public enum CGLineJoin { case miter, round, bevel }
public struct StrokeStyle { public init(lineWidth: CGFloat = 1, lineCap: CGLineCap = .butt, lineJoin: CGLineJoin = .miter, miterLimit: CGFloat = 10, dash: [CGFloat] = [], dashPhase: CGFloat = 0) {} }
@MainActor @preconcurrency public protocol Shape: Animatable, View where Body == Never { nonisolated func path(in rect: CGRect) -> Path }
extension Shape {
    public var body: Never { nothing() }
    public func fill<S: ShapeStyle>(_ s: S, style: FillStyle = FillStyle()) -> some View { self }; public func fill(style: FillStyle = FillStyle()) -> some View { self }
    public func stroke<S: ShapeStyle>(_ s: S, style: StrokeStyle, antialiased: Bool = true) -> some View { self }; public func stroke<S: ShapeStyle>(_ s: S, lineWidth: CGFloat = 1, antialiased: Bool = true) -> some View { self }
    public func stroke(style: StrokeStyle) -> some Shape { self }; public func stroke(lineWidth: CGFloat = 1) -> some Shape { self }
    public func trim(from: CGFloat = 0, to: CGFloat = 1) -> some Shape { self }; public func offset(x: CGFloat = 0, y: CGFloat = 0) -> some Shape { self }; public func rotation(_ a: Angle, anchor: UnitPoint = .center) -> some Shape { self }; public func scale(_ s: CGFloat, anchor: UnitPoint = .center) -> some Shape { self }
}
@MainActor @preconcurrency public protocol InsettableShape: Shape { associatedtype InsetShape: InsettableShape; nonisolated func inset(by amount: CGFloat) -> InsetShape }
extension InsettableShape {
    public func strokeBorder<S: ShapeStyle>(_ s: S, style: StrokeStyle, antialiased: Bool = true) -> some View { self }; public func strokeBorder<S: ShapeStyle>(_ s: S, lineWidth: CGFloat = 1, antialiased: Bool = true) -> some View { self }
    public func strokeBorder(style: StrokeStyle) -> some View { self }; public func strokeBorder(lineWidth: CGFloat = 1) -> some View { self }
}
public struct Rectangle: InsettableShape { public nonisolated init() {}; public nonisolated func path(in r: CGRect) -> Path { nothing() }; public nonisolated func inset(by a: CGFloat) -> Rectangle { self } }
public struct Circle: InsettableShape { public nonisolated init() {}; public nonisolated func path(in r: CGRect) -> Path { nothing() }; public nonisolated func inset(by a: CGFloat) -> Circle { self } }
public struct Ellipse: InsettableShape { public nonisolated init() {}; public nonisolated func path(in r: CGRect) -> Path { nothing() }; public nonisolated func inset(by a: CGFloat) -> Ellipse { self } }
public struct Capsule: InsettableShape { public nonisolated init(style: RoundedCornerStyle = .continuous) {}; public nonisolated func path(in r: CGRect) -> Path { nothing() }; public nonisolated func inset(by a: CGFloat) -> Capsule { self } }
public struct RoundedRectangle: InsettableShape { public nonisolated init(cornerRadius: CGFloat, style: RoundedCornerStyle = .continuous) {}; public nonisolated init(cornerSize: CGSize, style: RoundedCornerStyle = .continuous) {}; public nonisolated func path(in r: CGRect) -> Path { nothing() }; public nonisolated func inset(by a: CGFloat) -> RoundedRectangle { self } }
public struct UnevenRoundedRectangle: InsettableShape { public nonisolated init(topLeadingRadius: CGFloat = 0, bottomLeadingRadius: CGFloat = 0, bottomTrailingRadius: CGFloat = 0, topTrailingRadius: CGFloat = 0, style: RoundedCornerStyle = .continuous) {}; public nonisolated func path(in r: CGRect) -> Path { nothing() }; public nonisolated func inset(by a: CGFloat) -> UnevenRoundedRectangle { self } }

// MARK: letters and pictures

public struct Font: Hashable {
    public struct Weight: Hashable { public static let ultraLight = Weight(), thin = Weight(), light = Weight(), regular = Weight(), medium = Weight(), semibold = Weight(), bold = Weight(), heavy = Weight(), black = Weight() }
    public struct Width: Hashable { public init(_ v: CGFloat) {}; init() {}; public static let compressed = Width(), condensed = Width(), standard = Width(), expanded = Width() }
    public enum Design { case `default`, serif, rounded, monospaced }
    public enum TextStyle { case largeTitle, title, title2, title3, headline, subheadline, body, callout, footnote, caption, caption2 }
    public static func system(size: CGFloat, weight: Weight? = nil, design: Design? = nil) -> Font { nothing() }; public static func system(_ s: TextStyle, design: Design? = nil, weight: Weight? = nil) -> Font { nothing() }
    public static func custom(_ n: String, size: CGFloat) -> Font { nothing() }; public static func custom(_ n: String, fixedSize: CGFloat) -> Font { nothing() }; public init(_ f: UIFont) {}
    init() {}
    public static let largeTitle = Font(), title = Font(), title2 = Font(), title3 = Font(), headline = Font(), subheadline = Font(), body = Font(), callout = Font(), footnote = Font(), caption = Font(), caption2 = Font()
    public func weight(_ w: Weight) -> Font { self }; public func width(_ w: Width) -> Font { self }; public func bold() -> Font { self }; public func italic() -> Font { self }; public func monospacedDigit() -> Font { self }; public func leading(_ l: Leading) -> Font { self }
    public enum Leading { case standard, tight, loose }
}
public struct LocalizedStringKey: ExpressibleByStringInterpolation, Equatable { public init(_ s: String) {}; public init(stringLiteral: String) {} }
public struct Text: Plain, Equatable {
    public enum TruncationMode { case head, middle, tail }
    public init(_ k: LocalizedStringKey, tableName: String? = nil, bundle: Bundle? = nil, comment: StaticString? = nil) {}; @_disfavoredOverload public init<S: StringProtocol>(_ s: S) {}; public init(verbatim: String) {}; public init(_ i: Image) {}; public init(_ d: Date, style: DateStyle) {}; public init(_ a: AttributedString) {}
    public struct DateStyle { public static let time = DateStyle(), date = DateStyle(), relative = DateStyle(), offset = DateStyle(), timer = DateStyle() }
    public func font(_ f: Font?) -> Text { self }; public func fontWeight(_ w: Font.Weight?) -> Text { self }; public func foregroundColor(_ c: Color?) -> Text { self }; public func foregroundStyle<S: ShapeStyle>(_ s: S) -> Text { self }
    public func bold(_ on: Bool = true) -> Text { self }; public func italic(_ on: Bool = true) -> Text { self }; public func monospacedDigit() -> Text { self }; public func kerning(_ k: CGFloat) -> Text { self }; public func tracking(_ k: CGFloat) -> Text { self }; public func baselineOffset(_ k: CGFloat) -> Text { self }; public func strikethrough(_ on: Bool = true, color: Color? = nil) -> Text { self }; public func underline(_ on: Bool = true, color: Color? = nil) -> Text { self }
    public static func + (a: Text, b: Text) -> Text { a }
}
public struct AttributedString: Equatable { public init(_ s: String) {} }
public struct Image: Plain, Equatable {
    public enum ResizingMode { case tile, stretch }; public enum TemplateRenderingMode { case template, original }; public enum Interpolation { case none, low, medium, high }; public enum Scale { case small, medium, large }
    public enum Orientation { case up, down, left, right }
    public init(_ n: String, bundle: Bundle? = nil) {}; public init(systemName: String) {}; public init(systemName: String, variableValue: Double?) {}; public init(uiImage: UIImage) {}; public init(decorative: String, bundle: Bundle? = nil) {}; public init(decorative: CGImage, scale: CGFloat, orientation: Orientation = .up) {}
    public func resizable(capInsets: EdgeInsets = EdgeInsets(), resizingMode: ResizingMode = .stretch) -> Image { self }; public func renderingMode(_ m: TemplateRenderingMode?) -> Image { self }; public func interpolation(_ i: Interpolation) -> Image { self }; public func antialiased(_ on: Bool) -> Image { self }
}

// MARK: containers

public struct HStack<C: View>: Plain { public init(alignment: VerticalAlignment = .center, spacing: CGFloat? = nil, @ViewBuilder content: () -> C) {} }
public struct VStack<C: View>: Plain { public init(alignment: HorizontalAlignment = .center, spacing: CGFloat? = nil, @ViewBuilder content: () -> C) {} }
public struct ZStack<C: View>: Plain { public init(alignment: Alignment = .center, @ViewBuilder content: () -> C) {} }
public struct PinnedScrollableViews: OptionSet { public let rawValue: UInt32; public init(rawValue: UInt32) { self.rawValue = rawValue }; public static let sectionHeaders = PinnedScrollableViews(rawValue: 1), sectionFooters = PinnedScrollableViews(rawValue: 2) }
public struct LazyHStack<C: View>: Plain { public init(alignment: VerticalAlignment = .center, spacing: CGFloat? = nil, pinnedViews: PinnedScrollableViews = [], @ViewBuilder content: () -> C) {} }
public struct LazyVStack<C: View>: Plain { public init(alignment: HorizontalAlignment = .center, spacing: CGFloat? = nil, pinnedViews: PinnedScrollableViews = [], @ViewBuilder content: () -> C) {} }
public struct GridItem { public enum Size { case fixed(CGFloat), flexible(minimum: CGFloat = 10, maximum: CGFloat = .infinity), adaptive(minimum: CGFloat, maximum: CGFloat = .infinity) }; public init(_ s: Size = .flexible(), spacing: CGFloat? = nil, alignment: Alignment? = nil) {} }
public struct LazyVGrid<C: View>: Plain { public init(columns: [GridItem], alignment: HorizontalAlignment = .center, spacing: CGFloat? = nil, pinnedViews: PinnedScrollableViews = [], @ViewBuilder content: () -> C) {} }
public struct LazyHGrid<C: View>: Plain { public init(rows: [GridItem], alignment: VerticalAlignment = .center, spacing: CGFloat? = nil, pinnedViews: PinnedScrollableViews = [], @ViewBuilder content: () -> C) {} }
public struct ViewThatFits<C: View>: Plain { public init(in a: Axis.Set = [.horizontal, .vertical], @ViewBuilder content: () -> C) {} }
public struct Group<C: View>: Plain { public init(@ViewBuilder content: () -> C) {} }
public struct Spacer: Plain { public init(minLength: CGFloat? = nil) {} }
public struct Divider: Plain { public init() {} }
public struct ScrollView<C: View>: Plain { public init(_ axes: Axis.Set = .vertical, showsIndicators: Bool = true, @ViewBuilder content: () -> C) {} }
public struct ScrollViewProxy { public func scrollTo<ID: Hashable>(_ id: ID, anchor: UnitPoint? = nil) {} }
public struct ScrollViewReader<C: View>: Plain { public init(@ViewBuilder content: @escaping (ScrollViewProxy) -> C) {} }
public struct GeometryReader<C: View>: Plain { public init(@ViewBuilder content: @escaping (GeometryProxy) -> C) {} }
public struct ForEach<D: RandomAccessCollection, ID: Hashable, C: View>: Plain {
    public init(_ d: D, @ViewBuilder content: @escaping (D.Element) -> C) where D.Element: Identifiable, ID == D.Element.ID {}
    public init(_ d: D, id: KeyPath<D.Element, ID>, @ViewBuilder content: @escaping (D.Element) -> C) {}
}
extension ForEach where D == Range<Int>, ID == Int { public init(_ d: Range<Int>, @ViewBuilder content: @escaping (Int) -> C) {} }
public struct Section<P: View, C: View, F: View>: Plain {}
extension Section where F == EmptyView { public init(@ViewBuilder content: () -> C, @ViewBuilder header: () -> P) {} }
extension Section where P == EmptyView, F == EmptyView { public init(@ViewBuilder content: () -> C) {} }
extension Section where P == Text, F == EmptyView { public init(_ t: LocalizedStringKey, @ViewBuilder content: () -> C) {}; @_disfavoredOverload public init<S: StringProtocol>(_ t: S, @ViewBuilder content: () -> C) {} }
public protocol TimelineSchedule { associatedtype Entries }
public struct PeriodicTimelineSchedule: TimelineSchedule { public typealias Entries = [Date] }
public struct AnimationTimelineSchedule: TimelineSchedule { public typealias Entries = [Date] }
public struct EveryMinuteTimelineSchedule: TimelineSchedule { public typealias Entries = [Date] }
extension TimelineSchedule where Self == PeriodicTimelineSchedule { public static func periodic(from: Date, by: TimeInterval) -> PeriodicTimelineSchedule { nothing() } }
extension TimelineSchedule where Self == AnimationTimelineSchedule { public static var animation: AnimationTimelineSchedule { nothing() }; public static func animation(minimumInterval: Double? = nil, paused: Bool = false) -> AnimationTimelineSchedule { nothing() } }
extension TimelineSchedule where Self == EveryMinuteTimelineSchedule { public static var everyMinute: EveryMinuteTimelineSchedule { nothing() } }
public struct TimelineViewDefaultContext { public let date = Date() }
public struct TimelineView<S: TimelineSchedule, C: View>: Plain { public init(_ s: S, @ViewBuilder content: @escaping (TimelineViewDefaultContext) -> C) {} }
public struct GraphicsContext {
    public struct Shading { public static func color(_ c: Color) -> Shading { nothing() }; public static func style<S: ShapeStyle>(_ s: S) -> Shading { nothing() }; public static func linearGradient(_ g: Gradient, startPoint: CGPoint, endPoint: CGPoint) -> Shading { nothing() }; public static func radialGradient(_ g: Gradient, center: CGPoint, startRadius: CGFloat, endRadius: CGFloat) -> Shading { nothing() } }
    public struct Filter { public static func blur(radius: CGFloat) -> Filter { nothing() } }
    public struct ResolvedImage { public var size: CGSize { nothing() } }
    public var opacity: Double { get { nothing() } set {} }; public var blendMode: BlendMode { get { nothing() } set {} }
    public func fill(_ p: Path, with s: Shading, style: FillStyle = FillStyle()) {}; public func stroke(_ p: Path, with s: Shading, lineWidth: CGFloat = 1) {}; public func stroke(_ p: Path, with s: Shading, style: StrokeStyle) {}
    public func draw(_ i: Image, in r: CGRect) {}; public func draw(_ i: Image, at p: CGPoint, anchor: UnitPoint = .center) {}; public func draw(_ t: Text, at p: CGPoint, anchor: UnitPoint = .center) {}; public func resolve(_ i: Image) -> ResolvedImage { nothing() }; public func draw(_ i: ResolvedImage, in r: CGRect) {}
    public mutating func translateBy(x: CGFloat, y: CGFloat) {}; public mutating func scaleBy(x: CGFloat, y: CGFloat) {}; public mutating func rotate(by a: Angle) {}; public mutating func addFilter(_ f: Filter) {}; public mutating func clip(to p: Path) {}
}
public struct Canvas: Plain { public init(opaque: Bool = false, rendersAsynchronously: Bool = false, renderer: @escaping (inout GraphicsContext, CGSize) -> Void) {} }

// MARK: controls

public struct ButtonRole: Equatable { public static let destructive = ButtonRole(), cancel = ButtonRole() }
public struct Button<L: View>: Plain { public init(action: @escaping @MainActor () -> Void, @ViewBuilder label: () -> L) {}; public init(role: ButtonRole?, action: @escaping @MainActor () -> Void, @ViewBuilder label: () -> L) {} }
extension Button where L == Text {
    public init(_ t: LocalizedStringKey, action: @escaping @MainActor () -> Void) {}; @_disfavoredOverload public init<S: StringProtocol>(_ t: S, action: @escaping @MainActor () -> Void) {}
    public init(_ t: LocalizedStringKey, role: ButtonRole?, action: @escaping @MainActor () -> Void) {}; @_disfavoredOverload public init<S: StringProtocol>(_ t: S, role: ButtonRole?, action: @escaping @MainActor () -> Void) {}
}
public struct ButtonStyleConfiguration { public struct Label: Plain {}; public let role: ButtonRole?; public let label: Label; public let isPressed: Bool; init() { fatalError() } }
@MainActor @preconcurrency public protocol ButtonStyle { associatedtype Body: View; @ViewBuilder func makeBody(configuration: Configuration) -> Body; typealias Configuration = ButtonStyleConfiguration }
@MainActor @preconcurrency public protocol PrimitiveButtonStyle { associatedtype Body: View }
public struct PlainButtonStyle: PrimitiveButtonStyle { public typealias Body = EmptyView; public init() {} }; public struct BorderedButtonStyle: PrimitiveButtonStyle { public typealias Body = EmptyView; public init() {} }; public struct BorderedProminentButtonStyle: PrimitiveButtonStyle { public typealias Body = EmptyView; public init() {} }; public struct BorderlessButtonStyle: PrimitiveButtonStyle { public typealias Body = EmptyView; public init() {} }
extension PrimitiveButtonStyle where Self == PlainButtonStyle { public static var plain: PlainButtonStyle { nothing() } }
extension PrimitiveButtonStyle where Self == BorderedButtonStyle { public static var bordered: BorderedButtonStyle { nothing() } }
extension PrimitiveButtonStyle where Self == BorderedProminentButtonStyle { public static var borderedProminent: BorderedProminentButtonStyle { nothing() } }
extension PrimitiveButtonStyle where Self == BorderlessButtonStyle { public static var borderless: BorderlessButtonStyle { nothing() } }
public struct ButtonBorderShape { public static let automatic = ButtonBorderShape(), capsule = ButtonBorderShape(), circle = ButtonBorderShape(), roundedRectangle = ButtonBorderShape() }
public struct Label<T: View, I: View>: Plain { public init(@ViewBuilder title: () -> T, @ViewBuilder icon: () -> I) {} }
extension Label where T == Text, I == Image { public init(_ t: LocalizedStringKey, systemImage: String) {}; @_disfavoredOverload public init<S: StringProtocol>(_ t: S, systemImage: String) {} }
public protocol LabelStyle {}; public struct IconOnlyLabelStyle: LabelStyle {}; public struct TitleAndIconLabelStyle: LabelStyle {}
extension LabelStyle where Self == IconOnlyLabelStyle { public static var iconOnly: IconOnlyLabelStyle { nothing() } }
extension LabelStyle where Self == TitleAndIconLabelStyle { public static var titleAndIcon: TitleAndIconLabelStyle { nothing() } }
public struct Toggle<L: View>: Plain { public init(isOn: Binding<Bool>, @ViewBuilder label: () -> L) {} }
extension Toggle where L == Text { public init(_ t: LocalizedStringKey, isOn: Binding<Bool>) {}; @_disfavoredOverload public init<S: StringProtocol>(_ t: S, isOn: Binding<Bool>) {} }
public struct Slider: Plain { public init<V: BinaryFloatingPoint>(value: Binding<V>, in r: ClosedRange<V> = 0...1, onEditingChanged: @escaping (Bool) -> Void = { _ in }) {} }
public struct Picker<L: View, S: Hashable, C: View>: Plain {}
extension Picker where L == Text { public init(_ t: LocalizedStringKey, selection: Binding<S>, @ViewBuilder content: () -> C) {}; @_disfavoredOverload public init<T: StringProtocol>(_ t: T, selection: Binding<S>, @ViewBuilder content: () -> C) {} }
public struct TextField<L: View>: Plain {}
extension TextField where L == Text { public init(_ t: LocalizedStringKey, text: Binding<String>) {}; @_disfavoredOverload public init<S: StringProtocol>(_ t: S, text: Binding<String>) {}; public init(_ t: LocalizedStringKey, text: Binding<String>, prompt: Text?) {}; @_disfavoredOverload public init<S: StringProtocol>(_ t: S, text: Binding<String>, prompt: Text?) {} }
public struct SecureField<L: View>: Plain {}
extension SecureField where L == Text { public init(_ t: LocalizedStringKey, text: Binding<String>) {}; @_disfavoredOverload public init<S: StringProtocol>(_ t: S, text: Binding<String>) {}; public init(_ t: LocalizedStringKey, text: Binding<String>, prompt: Text?) {}; @_disfavoredOverload public init<S: StringProtocol>(_ t: S, text: Binding<String>, prompt: Text?) {} }
public protocol TextFieldStyle {}; public struct PlainTextFieldStyle: TextFieldStyle {}
extension TextFieldStyle where Self == PlainTextFieldStyle { public static var plain: PlainTextFieldStyle { nothing() } }
public struct ProgressView<L: View, V: View>: Plain {}
extension ProgressView where L == EmptyView, V == EmptyView { public init() {}; public init<T: BinaryFloatingPoint>(value: T?, total: T = 1) {} }
extension ProgressView where L == Text, V == EmptyView { public init(_ t: LocalizedStringKey) {}; @_disfavoredOverload public init<S: StringProtocol>(_ t: S) {} }
public protocol ProgressViewStyle {}; public struct CircularProgressViewStyle: ProgressViewStyle { public init() {}; public init(tint: Color) {} }; public struct LinearProgressViewStyle: ProgressViewStyle { public init() {}; public init(tint: Color) {} }
extension ProgressViewStyle where Self == CircularProgressViewStyle { public static var circular: CircularProgressViewStyle { nothing() } }
extension ProgressViewStyle where Self == LinearProgressViewStyle { public static var linear: LinearProgressViewStyle { nothing() } }
public struct Menu<L: View, C: View>: Plain { public init(@ViewBuilder content: () -> C, @ViewBuilder label: () -> L) {}; public init(@ViewBuilder content: () -> C, @ViewBuilder label: () -> L, primaryAction: @escaping () -> Void) {} }
extension Menu where L == Text { public init(_ t: LocalizedStringKey, @ViewBuilder content: () -> C) {}; @_disfavoredOverload public init<S: StringProtocol>(_ t: S, @ViewBuilder content: () -> C) {} }
public struct NavigationStack<D, R: View>: Plain { public init(@ViewBuilder root: () -> R) where D == NavigationPath {}; public init(path: Binding<NavigationPath>, @ViewBuilder root: () -> R) where D == NavigationPath {}; public init(path: Binding<D>, @ViewBuilder root: () -> R) where D: MutableCollection, D: RandomAccessCollection, D: RangeReplaceableCollection, D.Element: Hashable {} }
public struct NavigationPath { public init() {}; public mutating func append<V: Hashable>(_ v: V) {}; public mutating func removeLast(_ k: Int = 1) {}; public var count: Int { 0 }; public var isEmpty: Bool { true } }
public struct NavigationLink<L: View, D: View>: Plain { public init(@ViewBuilder destination: () -> D, @ViewBuilder label: () -> L) {}; public init(destination: D, @ViewBuilder label: () -> L) {} }
extension NavigationLink where D == Never { public init<V: Hashable>(value: V?, @ViewBuilder label: () -> L) {} }
public struct Link<L: View>: Plain { public init(destination: URL, @ViewBuilder label: () -> L) {} }
public struct ShareLink<L: View>: Plain { public init(item: URL, @ViewBuilder label: () -> L) {}; public init(item: String, @ViewBuilder label: () -> L) {} }

// MARK: movement

public struct Animation: Equatable {
    public static let `default` = Animation(), easeIn = Animation(), easeOut = Animation(), easeInOut = Animation(), linear = Animation(), spring = Animation(), snappy = Animation(), smooth = Animation(), bouncy = Animation()
    public static func easeIn(duration: Double) -> Animation { nothing() }; public static func easeOut(duration: Double) -> Animation { nothing() }; public static func easeInOut(duration: Double) -> Animation { nothing() }; public static func linear(duration: Double) -> Animation { nothing() }
    public static func timingCurve(_ a: Double, _ b: Double, _ c: Double, _ d: Double, duration: Double = 0.35) -> Animation { nothing() }
    public static func spring(response: Double = 0.55, dampingFraction: Double = 0.825, blendDuration: Double = 0) -> Animation { nothing() }; public static func interactiveSpring(response: Double = 0.15, dampingFraction: Double = 0.86, blendDuration: Double = 0.25) -> Animation { nothing() }; public static func interpolatingSpring(stiffness: Double, damping: Double) -> Animation { nothing() }
    public static func snappy(duration: Double = 0.5, extraBounce: Double = 0) -> Animation { nothing() }; public static func smooth(duration: Double = 0.5, extraBounce: Double = 0) -> Animation { nothing() }
    public func delay(_ d: Double) -> Animation { self }; public func speed(_ s: Double) -> Animation { self }; public func repeatForever(autoreverses: Bool = true) -> Animation { self }; public func repeatCount(_ n: Int, autoreverses: Bool = true) -> Animation { self }
}
public struct Transaction { public init() {}; public init(animation: Animation?) {}; public var animation: Animation? { get { nil } set {} }; public var disablesAnimations: Bool { get { false } set {} } }
@discardableResult public func withAnimation<R>(_ a: Animation? = .default, _ body: () throws -> R) rethrows -> R { try body() }
@discardableResult public func withTransaction<R>(_ t: Transaction, _ body: () throws -> R) rethrows -> R { try body() }
public struct AnyTransition {
    public static let opacity = AnyTransition(), identity = AnyTransition(), scale = AnyTransition(), slide = AnyTransition()
    public static func move(edge: Edge) -> AnyTransition { nothing() }; public static func scale(scale: CGFloat, anchor: UnitPoint = .center) -> AnyTransition { nothing() }; public static func offset(_ s: CGSize) -> AnyTransition { nothing() }; public static func offset(x: CGFloat = 0, y: CGFloat = 0) -> AnyTransition { nothing() }
    public static func asymmetric(insertion: AnyTransition, removal: AnyTransition) -> AnyTransition { nothing() }; public static func modifier<E: ViewModifier>(active: E, identity: E) -> AnyTransition { nothing() }
    public func combined(with o: AnyTransition) -> AnyTransition { self }; public func animation(_ a: Animation?) -> AnyTransition { self }
}
@MainActor @preconcurrency public protocol ViewModifier { associatedtype Body: View; @ViewBuilder func body(content: Content) -> Body; typealias Content = ModifierContent<Self> }
public struct ModifierContent<M>: Plain {}
public struct ContentTransition { public static let identity = ContentTransition(), opacity = ContentTransition(), interpolate = ContentTransition(); public static func numericText(countsDown: Bool = false) -> ContentTransition { nothing() }; public static let symbolEffect = ContentTransition() }
public protocol SymbolEffect {}; public protocol DiscreteSymbolEffect {}; public protocol IndefiniteSymbolEffect {}
public struct BounceSymbolEffect: SymbolEffect, DiscreteSymbolEffect {}; public struct PulseSymbolEffect: SymbolEffect, DiscreteSymbolEffect, IndefiniteSymbolEffect {}; public struct VariableColorSymbolEffect: SymbolEffect, IndefiniteSymbolEffect, DiscreteSymbolEffect { public var iterative: Self { self }; public var reversing: Self { self } }; public struct ReplaceSymbolEffect: SymbolEffect {}
extension SymbolEffect where Self == BounceSymbolEffect { public static var bounce: BounceSymbolEffect { nothing() } }
extension SymbolEffect where Self == PulseSymbolEffect { public static var pulse: PulseSymbolEffect { nothing() } }
extension SymbolEffect where Self == VariableColorSymbolEffect { public static var variableColor: VariableColorSymbolEffect { nothing() } }
extension SymbolEffect where Self == ReplaceSymbolEffect { public static var replace: ReplaceSymbolEffect { nothing() } }
extension ContentTransition { public static func symbolEffect<E: SymbolEffect>(_ e: E) -> ContentTransition { nothing() } }
public struct SymbolEffectOptions { public static let `default` = SymbolEffectOptions(), repeating = SymbolEffectOptions(), nonRepeating = SymbolEffectOptions(); public static func speed(_ s: Double) -> SymbolEffectOptions { nothing() } }

@MainActor @preconcurrency public protocol Gesture { associatedtype Value }
extension Gesture {
    public func onChanged(_ f: @escaping (Value) -> Void) -> AnyGesture<Value> where Value: Equatable { nothing() }
    public func onEnded(_ f: @escaping (Value) -> Void) -> AnyGesture<Value> { nothing() }
    public func updating<S>(_ s: GestureState<S>, body: @escaping (Value, inout S, inout Transaction) -> Void) -> AnyGesture<Value> { nothing() }
    public func simultaneously<G: Gesture>(with g: G) -> AnyGesture<(Value?, G.Value?)> { nothing() }
    public func exclusively<G: Gesture>(before g: G) -> AnyGesture<Void> { nothing() }
}
public struct AnyGesture<Value>: Gesture {}
public struct TapGesture: Gesture { public typealias Value = Void; public nonisolated init(count: Int = 1) {} }
public struct LongPressGesture: Gesture { public typealias Value = Bool; public nonisolated init(minimumDuration: Double = 0.5, maximumDistance: CGFloat = 10) {} }
public struct DragGesture: Gesture { public struct Value: Equatable { public var translation: CGSize { nothing() }; public var location: CGPoint { nothing() }; public var startLocation: CGPoint { nothing() }; public var predictedEndTranslation: CGSize { nothing() }; public var predictedEndLocation: CGPoint { nothing() }; public var velocity: CGSize { nothing() }; public var time: Date { nothing() }}; public nonisolated init(minimumDistance: CGFloat = 10, coordinateSpace: CoordinateSpace = .local) {} }
public struct SpatialTapGesture: Gesture { public struct Value: Equatable { public var location: CGPoint { nothing() } }; public nonisolated init(count: Int = 1) {} }
public struct MagnificationGesture: Gesture { public typealias Value = CGFloat; public nonisolated init() {} }
public struct GestureMask: OptionSet { public let rawValue: UInt32; public init(rawValue: UInt32) { self.rawValue = rawValue }; public static let all = GestureMask(rawValue: 3), gesture = GestureMask(rawValue: 1), subviews = GestureMask(rawValue: 2), none: GestureMask = [] }

// MARK: what can be done with a view

public struct AccessibilityTraits: OptionSet { public let rawValue: Int; public init(rawValue: Int) { self.rawValue = rawValue }; public static let isButton = AccessibilityTraits(rawValue: 1), isHeader = AccessibilityTraits(rawValue: 2), isSelected = AccessibilityTraits(rawValue: 4), isModal = AccessibilityTraits(rawValue: 8), isImage = AccessibilityTraits(rawValue: 16), updatesFrequently = AccessibilityTraits(rawValue: 32), startsMediaSession = AccessibilityTraits(rawValue: 64), allowsDirectInteraction = AccessibilityTraits(rawValue: 128), isStaticText = AccessibilityTraits(rawValue: 256) }
public struct AccessibilityChildBehavior { public static let ignore = AccessibilityChildBehavior(), contain = AccessibilityChildBehavior(), combine = AccessibilityChildBehavior() }
public enum AccessibilityAdjustmentDirection { case increment, decrement }
public struct AccessibilityActionKind { public static let `default` = AccessibilityActionKind(), escape = AccessibilityActionKind(), magicTap = AccessibilityActionKind() }
public enum Visibility { case automatic, visible, hidden }
public struct SubmitLabel { public static let done = SubmitLabel(), go = SubmitLabel(), search = SubmitLabel(), next = SubmitLabel(), `return` = SubmitLabel(), join = SubmitLabel() }
public struct SubmitTriggers: OptionSet { public let rawValue: Int; public init(rawValue: Int) { self.rawValue = rawValue }; public static let text = SubmitTriggers(rawValue: 1), search = SubmitTriggers(rawValue: 2) }
public struct TextInputAutocapitalization { public static var never: TextInputAutocapitalization { nothing() }; public static var words: TextInputAutocapitalization { nothing() }; public static var sentences: TextInputAutocapitalization { nothing() }; public static var characters: TextInputAutocapitalization { nothing() } }
public struct ScrollDismissesKeyboardMode { public static var automatic: ScrollDismissesKeyboardMode { nothing() }; public static var immediately: ScrollDismissesKeyboardMode { nothing() }; public static var interactively: ScrollDismissesKeyboardMode { nothing() }; public static var never: ScrollDismissesKeyboardMode { nothing() } }
public struct PresentationDetent: Hashable { public static let medium = PresentationDetent(), large = PresentationDetent(); public static func height(_ h: CGFloat) -> PresentationDetent { nothing() }; public static func fraction(_ f: CGFloat) -> PresentationDetent { nothing() } }
public struct ToolbarPlacement { public static var navigationBar: ToolbarPlacement { nothing() }; public static var tabBar: ToolbarPlacement { nothing() }; public static var bottomBar: ToolbarPlacement { nothing() } }
public struct ToolbarItemPlacement { public static let automatic = ToolbarItemPlacement(), principal = ToolbarItemPlacement(), navigationBarLeading = ToolbarItemPlacement(), navigationBarTrailing = ToolbarItemPlacement(), topBarLeading = ToolbarItemPlacement(), topBarTrailing = ToolbarItemPlacement(), cancellationAction = ToolbarItemPlacement(), confirmationAction = ToolbarItemPlacement(), keyboard = ToolbarItemPlacement(), bottomBar = ToolbarItemPlacement() }
@MainActor public protocol ToolbarContent {}
public struct ToolbarItem<C: View>: ToolbarContent { public init(placement: ToolbarItemPlacement = .automatic, @ViewBuilder content: () -> C) {} }
public struct ToolbarItemGroup<C: View>: ToolbarContent { public init(placement: ToolbarItemPlacement = .automatic, @ViewBuilder content: () -> C) {} }
public struct TupleToolbar: ToolbarContent {}
@resultBuilder public enum ToolbarContentBuilder { public static func buildBlock<C: ToolbarContent>(_ c: C) -> C { c }; public static func buildBlock<A: ToolbarContent, B: ToolbarContent>(_ a: A, _ b: B) -> TupleToolbar { nothing() }; public static func buildIf<C: ToolbarContent>(_ c: C?) -> TupleToolbar { nothing() } }
public struct NavigationBarItem { public enum TitleDisplayMode { case automatic, inline, large } }
public enum MoveCommandDirection { case up, down, left, right }
public protocol PreferenceKey { associatedtype Value; static var defaultValue: Value { get }; static func reduce(value: inout Value, nextValue: () -> Value) }
public struct MatchedGeometryProperties: OptionSet { public let rawValue: UInt32; public init(rawValue: UInt32) { self.rawValue = rawValue }; public static let position = MatchedGeometryProperties(rawValue: 1), size = MatchedGeometryProperties(rawValue: 2), frame = MatchedGeometryProperties(rawValue: 3) }
public struct ContentMarginPlacement { public static var automatic: ContentMarginPlacement { nothing() }; public static var scrollContent: ContentMarginPlacement { nothing() }; public static var scrollIndicators: ContentMarginPlacement { nothing() } }
public protocol ScrollTargetBehavior {}; public struct PagingScrollTargetBehavior: ScrollTargetBehavior {}; public struct ViewAlignedScrollTargetBehavior: ScrollTargetBehavior {}
extension ScrollTargetBehavior where Self == PagingScrollTargetBehavior { public static var paging: PagingScrollTargetBehavior { nothing() } }
extension ScrollTargetBehavior where Self == ViewAlignedScrollTargetBehavior { public static var viewAligned: ViewAlignedScrollTargetBehavior { nothing() } }
public protocol NavigationTransition {}; public struct ZoomNavigationTransition: NavigationTransition {}
extension NavigationTransition where Self == ZoomNavigationTransition { public static func zoom(sourceID: some Hashable, in n: Namespace.ID) -> ZoomNavigationTransition { nothing() } }
public struct Glass { public static let regular = Glass(), clear = Glass(), identity = Glass(); public func tint(_ c: Color?) -> Glass { self }; public func interactive(_ on: Bool = true) -> Glass { self } }
public struct EquatableView<C: View & Equatable>: Plain {}

extension View {
    public func padding(_ e: Edge.Set = .all, _ l: CGFloat? = nil) -> some View { self }; public func padding(_ l: CGFloat) -> some View { self }; public func padding(_ i: EdgeInsets) -> some View { self }
    public func frame(width: CGFloat? = nil, height: CGFloat? = nil, alignment: Alignment = .center) -> some View { self }
    public func frame(minWidth: CGFloat? = nil, idealWidth: CGFloat? = nil, maxWidth: CGFloat? = nil, minHeight: CGFloat? = nil, idealHeight: CGFloat? = nil, maxHeight: CGFloat? = nil, alignment: Alignment = .center) -> some View { self }
    public func offset(x: CGFloat = 0, y: CGFloat = 0) -> some View { self }; public func offset(_ s: CGSize) -> some View { self }; public func position(x: CGFloat = 0, y: CGFloat = 0) -> some View { self }; public func position(_ p: CGPoint) -> some View { self }
    public func fixedSize() -> some View { self }; public func fixedSize(horizontal: Bool, vertical: Bool) -> some View { self }; public func layoutPriority(_ v: Double) -> some View { self }; public func zIndex(_ v: Double) -> some View { self }
    public func aspectRatio(_ r: CGFloat? = nil, contentMode: ContentMode) -> some View { self }; public func aspectRatio(_ r: CGSize, contentMode: ContentMode) -> some View { self }; public func scaledToFit() -> some View { self }; public func scaledToFill() -> some View { self }
    public func ignoresSafeArea(_ r: SafeAreaRegions = .all, edges: Edge.Set = .all) -> some View { self }; public func alignmentGuide(_ g: HorizontalAlignment, computeValue: @escaping (CGSize) -> CGFloat) -> some View { self }
    public func safeAreaInset<V: View>(edge: VerticalEdge, alignment: HorizontalAlignment = .center, spacing: CGFloat? = nil, @ViewBuilder content: () -> V) -> some View { self }; public func safeAreaPadding(_ e: Edge.Set = .all, _ l: CGFloat? = nil) -> some View { self }
    public func background<S: ShapeStyle>(_ s: S, ignoresSafeAreaEdges: Edge.Set = .all) -> some View { self }; public func background<S: ShapeStyle, T: Shape>(_ s: S, in t: T, fillStyle: FillStyle = FillStyle()) -> some View { self }; public func background<V: View>(alignment: Alignment = .center, @ViewBuilder content: () -> V) -> some View { self }; @_disfavoredOverload public func background<V: View>(_ v: V, alignment: Alignment = .center) -> some View { self }
    public func overlay<V: View>(alignment: Alignment = .center, @ViewBuilder content: () -> V) -> some View { self }; @_disfavoredOverload public func overlay<V: View>(_ v: V, alignment: Alignment = .center) -> some View { self }; public func overlay<S: ShapeStyle>(_ s: S, ignoresSafeAreaEdges: Edge.Set = .all) -> some View { self }
    public func mask<V: View>(alignment: Alignment = .center, @ViewBuilder _ m: () -> V) -> some View { self }; public func mask<V: View>(_ m: V) -> some View { self }
    public func clipShape<S: Shape>(_ s: S, style: FillStyle = FillStyle()) -> some View { self }; public func clipped(antialiased: Bool = false) -> some View { self }; public func cornerRadius(_ r: CGFloat, antialiased: Bool = true) -> some View { self }; public func contentShape<S: Shape>(_ s: S, eoFill: Bool = false) -> some View { self }; public func border<S: ShapeStyle>(_ s: S, width: CGFloat = 1) -> some View { self }
    public func font(_ f: Font?) -> some View { self }; public func fontWeight(_ w: Font.Weight?) -> some View { self }; public func bold(_ on: Bool = true) -> some View { self }; public func italic(_ on: Bool = true) -> some View { self }; public func monospacedDigit() -> some View { self }; public func kerning(_ k: CGFloat) -> some View { self }; public func tracking(_ k: CGFloat) -> some View { self }
    public func symbolRenderingMode(_ m: SymbolRenderingMode?) -> some View { self }
    public func foregroundColor(_ c: Color?) -> some View { self }; public func foregroundStyle<S: ShapeStyle>(_ s: S) -> some View { self }; public func foregroundStyle<A: ShapeStyle, B: ShapeStyle>(_ a: A, _ b: B) -> some View { self }; public func tint<S: ShapeStyle>(_ s: S?) -> some View { self }; public func tint(_ c: Color?) -> some View { self }; public func accentColor(_ c: Color?) -> some View { self }
    public func lineLimit(_ n: Int?) -> some View { self }; public func lineLimit(_ n: Int, reservesSpace: Bool) -> some View { self }; public func lineLimit(_ r: ClosedRange<Int>) -> some View { self }; public func lineSpacing(_ s: CGFloat) -> some View { self }; public func multilineTextAlignment(_ a: TextAlignment) -> some View { self }; public func minimumScaleFactor(_ f: CGFloat) -> some View { self }; public func truncationMode(_ m: Text.TruncationMode) -> some View { self }; public func allowsTightening(_ on: Bool) -> some View { self }; public func textCase(_ c: Text.Case?) -> some View { self }
    public func opacity(_ o: Double) -> some View { self }; public func blur(radius: CGFloat, opaque: Bool = false) -> some View { self }; public func brightness(_ a: Double) -> some View { self }; public func contrast(_ a: Double) -> some View { self }; public func saturation(_ a: Double) -> some View { self }; public func grayscale(_ a: Double) -> some View { self }; public func hueRotation(_ a: Angle) -> some View { self }; public func colorMultiply(_ c: Color) -> some View { self }; public func blendMode(_ m: BlendMode) -> some View { self }; public func compositingGroup() -> some View { self }; public func drawingGroup(opaque: Bool = false) -> some View { self }
    public func shadow(color: Color = .black, radius: CGFloat, x: CGFloat = 0, y: CGFloat = 0) -> some View { self }; public func scaleEffect(_ s: CGFloat, anchor: UnitPoint = .center) -> some View { self }; public func scaleEffect(x: CGFloat = 1, y: CGFloat = 1, anchor: UnitPoint = .center) -> some View { self }; public func scaleEffect(_ s: CGSize, anchor: UnitPoint = .center) -> some View { self }
    public func rotationEffect(_ a: Angle, anchor: UnitPoint = .center) -> some View { self }; public func rotation3DEffect(_ a: Angle, axis: (x: CGFloat, y: CGFloat, z: CGFloat), anchor: UnitPoint = .center, anchorZ: CGFloat = 0, perspective: CGFloat = 1) -> some View { self }
    public func animation<V: Equatable>(_ a: Animation?, value: V) -> some View { self }; public func transition(_ t: AnyTransition) -> some View { self }; public func transaction(_ f: @escaping (inout Transaction) -> Void) -> some View { self }; public func contentTransition(_ t: ContentTransition) -> some View { self }; public func matchedGeometryEffect<ID: Hashable>(id: ID, in n: Namespace.ID, properties: MatchedGeometryProperties = .frame, anchor: UnitPoint = .center, isSource: Bool = true) -> some View { self }
    public func symbolEffect<E: DiscreteSymbolEffect & SymbolEffect, V: Equatable>(_ e: E, options: SymbolEffectOptions = .default, value: V) -> some View { self }; public func symbolEffect<E: IndefiniteSymbolEffect & SymbolEffect>(_ e: E, options: SymbolEffectOptions = .default, isActive: Bool = true) -> some View { self }
    public func onAppear(perform f: (() -> Void)? = nil) -> some View { self }; public func onDisappear(perform f: (() -> Void)? = nil) -> some View { self }; public func task(priority: TaskPriority = .userInitiated, _ f: @escaping @MainActor @Sendable () async -> Void) -> some View { self }; public func task<T: Equatable>(id: T, priority: TaskPriority = .userInitiated, _ f: @escaping @MainActor @Sendable () async -> Void) -> some View { self }
    public func onChange<V: Equatable>(of v: V, perform f: @escaping (V) -> Void) -> some View { self }; public func onChange<V: Equatable>(of v: V, initial: Bool = false, _ f: @escaping (V, V) -> Void) -> some View { self }; public func onChange<V: Equatable>(of v: V, initial: Bool = false, _ f: @escaping () -> Void) -> some View { self }
    public func onReceive<P: Publisher>(_ p: P, perform f: @escaping (P.Output) -> Void) -> some View where P.Failure == Never { self }; public func onOpenURL(perform f: @escaping (URL) -> Void) -> some View { self }; public func onSubmit(of t: SubmitTriggers = .text, _ f: @escaping () -> Void) -> some View { self }; public func onMoveCommand(perform f: ((MoveCommandDirection) -> Void)?) -> some View { self }; public func onPlayPauseCommand(perform f: (() -> Void)?) -> some View { self }; public func onExitCommand(perform f: (() -> Void)?) -> some View { self }
    public func onTapGesture(count: Int = 1, perform f: @escaping () -> Void) -> some View { self }; public func onTapGesture(count: Int = 1, coordinateSpace: CoordinateSpace = .local, perform f: @escaping (CGPoint) -> Void) -> some View { self }; public func scrollTransition(_ c: ScrollTransitionConfiguration = .interactive, axis: Axis? = nil, transition: @escaping @Sendable (EmptyVisualEffect, ScrollTransitionPhase) -> some VisualEffect) -> some View { self }; public func onLongPressGesture(minimumDuration: Double = 0.5, maximumDistance: CGFloat = 10, perform f: @escaping () -> Void, onPressingChanged: ((Bool) -> Void)? = nil) -> some View { self }; public func onLongPressGesture(minimumDuration: Double = 0.5, perform f: @escaping () -> Void) -> some View { self }
    public func gesture<G: Gesture>(_ g: G, including m: GestureMask = .all) -> some View { self }; public func simultaneousGesture<G: Gesture>(_ g: G, including m: GestureMask = .all) -> some View { self }; public func highPriorityGesture<G: Gesture>(_ g: G, including m: GestureMask = .all) -> some View { self }; public func allowsHitTesting(_ on: Bool) -> some View { self }; public func disabled(_ on: Bool) -> some View { self }
    public func buttonStyle<S: ButtonStyle>(_ s: S) -> some View { self }; public func buttonStyle<S: PrimitiveButtonStyle>(_ s: S) -> some View { self }; public func buttonBorderShape(_ s: ButtonBorderShape) -> some View { self }; public func labelStyle<S: LabelStyle>(_ s: S) -> some View { self }; public func labelsHidden() -> some View { self }; public func progressViewStyle<S: ProgressViewStyle>(_ s: S) -> some View { self }; public func textFieldStyle<S: TextFieldStyle>(_ s: S) -> some View { self }; public func menuOrder(_ o: MenuOrder) -> some View { self }; public func menuIndicator(_ v: Visibility) -> some View { self }; public func tag<V: Hashable>(_ v: V) -> some View { self }
    public func keyboardType(_ t: UIKeyboardType) -> some View { self }; public func textContentType(_ t: UITextContentType?) -> some View { self }; public func textInputAutocapitalization(_ a: TextInputAutocapitalization?) -> some View { self }; public func autocorrectionDisabled(_ on: Bool = true) -> some View { self }; public func submitLabel(_ l: SubmitLabel) -> some View { self }; public func focused(_ b: FocusState<Bool>.Binding) -> some View { self }; public func focused<V: Hashable>(_ b: FocusState<V>.Binding, equals v: V) -> some View { self }; public func focusable(_ on: Bool = true) -> some View { self }; public func scrollDismissesKeyboard(_ m: ScrollDismissesKeyboardMode) -> some View { self }; public func scrollDisabled(_ on: Bool) -> some View { self }; public func scrollIndicators(_ v: ScrollIndicatorVisibility, axes: Axis.Set = [.vertical, .horizontal]) -> some View { self }; public func scrollContentBackground(_ v: Visibility) -> some View { self }; public func scrollClipDisabled(_ on: Bool = true) -> some View { self }; public func scrollTargetBehavior<B: ScrollTargetBehavior>(_ b: B) -> some View { self }; public func scrollTargetLayout(isEnabled: Bool = true) -> some View { self }; public func scrollPosition<ID: Hashable>(id: Binding<ID?>, anchor: UnitPoint? = nil) -> some View { self }; public func contentMargins(_ e: Edge.Set = .all, _ l: CGFloat?, for p: ContentMarginPlacement = .automatic) -> some View { self }; public func refreshable(action: @escaping @Sendable () async -> Void) -> some View { self }
    public func sheet<C: View>(isPresented: Binding<Bool>, onDismiss: (() -> Void)? = nil, @ViewBuilder content: @escaping () -> C) -> some View { self }; public func sheet<I: Identifiable, C: View>(item: Binding<I?>, onDismiss: (() -> Void)? = nil, @ViewBuilder content: @escaping (I) -> C) -> some View { self }; public func fullScreenCover<C: View>(isPresented: Binding<Bool>, onDismiss: (() -> Void)? = nil, @ViewBuilder content: @escaping () -> C) -> some View { self }; public func fullScreenCover<I: Identifiable, C: View>(item: Binding<I?>, onDismiss: (() -> Void)? = nil, @ViewBuilder content: @escaping (I) -> C) -> some View { self }
    public func presentationDetents(_ d: Set<PresentationDetent>) -> some View { self }; public func presentationDragIndicator(_ v: Visibility) -> some View { self }; public func presentationCornerRadius(_ r: CGFloat?) -> some View { self }; public func presentationBackground<S: ShapeStyle>(_ s: S) -> some View { self }; public func presentationBackground<V: View>(alignment: Alignment = .center, @ViewBuilder content: () -> V) -> some View { self }; public func interactiveDismissDisabled(_ on: Bool = true) -> some View { self }
    public func alert<A: View>(_ t: LocalizedStringKey, isPresented: Binding<Bool>, @ViewBuilder actions: () -> A) -> some View { self }; public func alert<A: View, M: View>(_ t: LocalizedStringKey, isPresented: Binding<Bool>, @ViewBuilder actions: () -> A, @ViewBuilder message: () -> M) -> some View { self }; @_disfavoredOverload public func alert<S: StringProtocol, A: View>(_ t: S, isPresented: Binding<Bool>, @ViewBuilder actions: () -> A) -> some View { self }; @_disfavoredOverload public func alert<S: StringProtocol, A: View, M: View>(_ t: S, isPresented: Binding<Bool>, @ViewBuilder actions: () -> A, @ViewBuilder message: () -> M) -> some View { self }
    @_disfavoredOverload public func confirmationDialog<S: StringProtocol, A: View, M: View, T>(_ t: S, isPresented: Binding<Bool>, titleVisibility: Visibility = .automatic, presenting: T?, @ViewBuilder actions: (T) -> A, @ViewBuilder message: (T) -> M) -> some View { self }
    public func confirmationDialog<A: View>(_ t: LocalizedStringKey, isPresented: Binding<Bool>, titleVisibility: Visibility = .automatic, @ViewBuilder actions: () -> A) -> some View { self }; @_disfavoredOverload public func confirmationDialog<S: StringProtocol, A: View>(_ t: S, isPresented: Binding<Bool>, titleVisibility: Visibility = .automatic, @ViewBuilder actions: () -> A) -> some View { self }; public func confirmationDialog<A: View, M: View>(_ t: LocalizedStringKey, isPresented: Binding<Bool>, titleVisibility: Visibility = .automatic, @ViewBuilder actions: () -> A, @ViewBuilder message: () -> M) -> some View { self }; @_disfavoredOverload public func confirmationDialog<S: StringProtocol, A: View, M: View>(_ t: S, isPresented: Binding<Bool>, titleVisibility: Visibility = .automatic, @ViewBuilder actions: () -> A, @ViewBuilder message: () -> M) -> some View { self }
    public func contextMenu<M: View>(@ViewBuilder menuItems: () -> M) -> some View { self }; public func fileImporter(isPresented: Binding<Bool>, allowedContentTypes: [UTType], onCompletion: @escaping (Result<URL, any Error>) -> Void) -> some View { self }; public func fileImporter(isPresented: Binding<Bool>, allowedContentTypes: [UTType], allowsMultipleSelection: Bool, onCompletion: @escaping (Result<[URL], any Error>) -> Void) -> some View { self }
    public func navigationTitle(_ t: LocalizedStringKey) -> some View { self }; @_disfavoredOverload public func navigationTitle<S: StringProtocol>(_ t: S) -> some View { self }; public func navigationBarTitleDisplayMode(_ m: NavigationBarItem.TitleDisplayMode) -> some View { self }; public func navigationBarBackButtonHidden(_ on: Bool = true) -> some View { self }; public func navigationDestination<D: Hashable, C: View>(for d: D.Type, @ViewBuilder destination: @escaping (D) -> C) -> some View { self }; public func navigationDestination<C: View>(isPresented: Binding<Bool>, @ViewBuilder destination: () -> C) -> some View { self }; public func navigationDestination<D: Hashable, C: View>(item: Binding<D?>, @ViewBuilder destination: @escaping (D) -> C) -> some View { self }; public func navigationTransition(_ t: some NavigationTransition) -> some View { self }; public func matchedTransitionSource(id: some Hashable, in n: Namespace.ID) -> some View { self }
    public func toolbar<C: View>(@ViewBuilder content: () -> C) -> some View { self }; public func toolbar<C: ToolbarContent>(@ToolbarContentBuilder content: () -> C) -> some View { self }; public func toolbar(_ v: Visibility, for b: ToolbarPlacement...) -> some View { self }; public func toolbarBackground(_ v: Visibility, for b: ToolbarPlacement...) -> some View { self }; public func toolbarBackground<S: ShapeStyle>(_ s: S, for b: ToolbarPlacement...) -> some View { self }; public func toolbarColorScheme(_ c: ColorScheme?, for b: ToolbarPlacement...) -> some View { self }; public func statusBarHidden(_ on: Bool = true) -> some View { self }; public func persistentSystemOverlays(_ v: Visibility) -> some View { self }; public func preferredColorScheme(_ c: ColorScheme?) -> some View { self }; public func colorScheme(_ c: ColorScheme) -> some View { self }; public func dynamicTypeSize(_ s: DynamicTypeSize) -> some View { self }; public func dynamicTypeSize<R: RangeExpression>(_ r: R) -> some View where R.Bound == DynamicTypeSize { self }
    public func environment<V>(_ k: WritableKeyPath<EnvironmentValues, V>, _ v: V) -> some View { self }; public func environmentObject<O: ObservableObject>(_ o: O) -> some View { self }; public func modifier<M: ViewModifier>(_ m: M) -> some View { self }; public func id<ID: Hashable>(_ id: ID) -> some View { self }; public func coordinateSpace(name: some Hashable) -> some View { self }; public func preference<K: PreferenceKey>(key: K.Type, value: K.Value) -> some View { self }; public func onPreferenceChange<K: PreferenceKey>(_ k: K.Type, perform f: @escaping (K.Value) -> Void) -> some View where K.Value: Equatable { self }; public func hidden() -> some View { self }; public func redacted(reason: RedactionReasons) -> some View { self }; public func defersSystemGestures(on e: Edge.Set) -> some View { self }
    public func accessibilityLabel(_ t: LocalizedStringKey) -> some View { self }; @_disfavoredOverload public func accessibilityLabel<S: StringProtocol>(_ t: S) -> some View { self }; public func accessibilityLabel(_ t: Text) -> some View { self }; public func accessibilityValue(_ t: LocalizedStringKey) -> some View { self }; @_disfavoredOverload public func accessibilityValue<S: StringProtocol>(_ t: S) -> some View { self }; public func accessibilityHint(_ t: LocalizedStringKey) -> some View { self }; @_disfavoredOverload public func accessibilityHint<S: StringProtocol>(_ t: S) -> some View { self }; public func accessibilityHidden(_ on: Bool) -> some View { self }; public func accessibilityAddTraits(_ t: AccessibilityTraits) -> some View { self }; public func accessibilityRemoveTraits(_ t: AccessibilityTraits) -> some View { self }; public func accessibilityElement(children: AccessibilityChildBehavior = .ignore) -> some View { self }; public func accessibilityIdentifier(_ i: String) -> some View { self }; public func accessibilityAction(_ k: AccessibilityActionKind = .default, _ f: @escaping () -> Void) -> some View { self }; public func accessibilityAction(named n: LocalizedStringKey, _ f: @escaping () -> Void) -> some View { self }; public func accessibilityAdjustableAction(_ f: @escaping (AccessibilityAdjustmentDirection) -> Void) -> some View { self }; public func accessibilitySortPriority(_ p: Double) -> some View { self }; public func accessibilityInputLabels(_ l: [LocalizedStringKey]) -> some View { self }
    public func glassEffect(_ g: Glass = .regular, in s: some Shape = Capsule()) -> some View { self }; public func onGeometryChange<T: Equatable>(for t: T.Type, of f: @escaping (GeometryProxy) -> T, action: @escaping (T) -> Void) -> some View { self }; public func sensoryFeedback<T: Equatable>(_ f: SensoryFeedback, trigger: T) -> some View { self }
}
extension View where Self: Equatable { public func equatable() -> EquatableView<Self> { nothing() } }
extension Text { public enum Case { case uppercase, lowercase } }
public struct RedactionReasons: OptionSet { public let rawValue: Int; public init(rawValue: Int) { self.rawValue = rawValue }; public static let placeholder = RedactionReasons(rawValue: 1) }
public struct SensoryFeedback { public static let selection = SensoryFeedback(), success = SensoryFeedback() }
public struct MenuOrder { public static var fixed: MenuOrder { nothing() }; public static var automatic: MenuOrder { nothing() }; public static var priority: MenuOrder { nothing() } }
public struct ScrollIndicatorVisibility { public static var automatic: ScrollIndicatorVisibility { nothing() }; public static var hidden: ScrollIndicatorVisibility { nothing() }; public static var never: ScrollIndicatorVisibility { nothing() }; public static var visible: ScrollIndicatorVisibility { nothing() } }

@MainActor @preconcurrency public protocol Scene { associatedtype Body: Scene; @SceneBuilder var body: Body { get } }
extension Never: Scene {}
@resultBuilder public enum SceneBuilder { public static func buildBlock<C: Scene>(_ c: C) -> C { c } }
public struct WindowGroup<C: View>: Scene { public init(@ViewBuilder content: @escaping () -> C) {}; public var body: Never { fatalError() } }
@MainActor @preconcurrency public protocol App { associatedtype Body: Scene; @SceneBuilder var body: Body { get }; init() }
extension App { public static func main() {} }
@MainActor @propertyWrapper public struct UIApplicationDelegateAdaptor<D: NSObject & UIApplicationDelegate>: DynamicProperty { public init(_ t: D.Type) {}; public var wrappedValue: D { nothing() } }
@MainActor @preconcurrency public protocol UIViewRepresentable: View where Body == Never {
    associatedtype UIViewType: UIView; associatedtype Coordinator = Void; typealias Context = UIViewRepresentableContext<Self>
    func makeUIView(context: Context) -> UIViewType; func updateUIView(_ v: UIViewType, context: Context); static func dismantleUIView(_ v: UIViewType, coordinator: Coordinator); func makeCoordinator() -> Coordinator; func sizeThatFits(_ p: ProposedViewSize, uiView: UIViewType, context: Context) -> CGSize?
}
extension UIViewRepresentable { public var body: Never { nothing() }; public static func dismantleUIView(_ v: UIViewType, coordinator: Coordinator) {}; public func sizeThatFits(_ p: ProposedViewSize, uiView: UIViewType, context: Context) -> CGSize? { nil } }
extension UIViewRepresentable where Coordinator == Void { public func makeCoordinator() {} }
@MainActor public struct UIViewRepresentableContext<R: UIViewRepresentable> { public let coordinator: R.Coordinator; public var transaction: Transaction { nothing() }; public var environment: EnvironmentValues { nothing() } }
@MainActor public struct UIHostingConfiguration<C: View>: UIContentConfiguration { public init(@ViewBuilder content: () -> C) {}; public func margins(_ e: Edge.Set = .all, _ l: CGFloat) -> UIHostingConfiguration<C> { self }; public func minSize(width: CGFloat? = nil, height: CGFloat? = nil) -> UIHostingConfiguration<C> { self }; public func background<S: ShapeStyle>(_ s: S) -> UIHostingConfiguration<C> { self } }
@preconcurrency @MainActor open class UIHostingController<C: View>: UIViewController { public init(rootView: C) { super.init() }; public var rootView: C { get { nothing() } set {} } }

// MARK: - Core Graphics and Quartz

public final class CGColor { public init() {} ; public var components: [CGFloat]? { nil } }
public final class CGColorSpace { public static let sRGB = "" as CFString; public init?(name: CFString) {} }
public func CGColorSpaceCreateDeviceRGB() -> CGColorSpace { nothing() }
public func CGColorSpaceCreateDeviceGray() -> CGColorSpace { nothing() }
public enum CGImageAlphaInfo: UInt32 { case none, premultipliedLast, premultipliedFirst, last, first, noneSkipLast, noneSkipFirst, alphaOnly }
public struct CGBitmapInfo: OptionSet { public let rawValue: UInt32; public init(rawValue: UInt32) { self.rawValue = rawValue }; public static let byteOrder32Little = CGBitmapInfo(rawValue: 1), byteOrder32Big = CGBitmapInfo(rawValue: 2) }
public final class CGDataProvider { public init?(data: Any) {} }
public enum CGColorRenderingIntent { case defaultIntent }
public enum CGInterpolationQuality { case none, low, medium, high, `default` }
public final class CGImage { public var width: Int { 0 }; public var height: Int { 0 }; public var bytesPerRow: Int { 0 }; public init?(width: Int, height: Int, bitsPerComponent: Int, bitsPerPixel: Int, bytesPerRow: Int, space: CGColorSpace, bitmapInfo: CGBitmapInfo, provider: CGDataProvider, decode: UnsafePointer<CGFloat>?, shouldInterpolate: Bool, intent: CGColorRenderingIntent) {}; public func cropping(to r: CGRect) -> CGImage? { nil } }
public struct CGAffineTransform: Equatable { public init() {}; public init(translationX: CGFloat, y: CGFloat) {}; public init(scaleX: CGFloat, y: CGFloat) {}; public init(rotationAngle: CGFloat) {}; public static let identity = CGAffineTransform(); public func scaledBy(x: CGFloat, y: CGFloat) -> CGAffineTransform { self }; public func translatedBy(x: CGFloat, y: CGFloat) -> CGAffineTransform { self } }
public class CGPath { public init(rect: CGRect, transform: UnsafePointer<CGAffineTransform>?) {}; public init(roundedRect: CGRect, cornerWidth: CGFloat, cornerHeight: CGFloat, transform: UnsafePointer<CGAffineTransform>?) {} }
public final class CGContext {
    public init?(data: UnsafeMutableRawPointer?, width: Int, height: Int, bitsPerComponent: Int, bytesPerRow: Int, space: CGColorSpace, bitmapInfo: UInt32) {}
    public var interpolationQuality: CGInterpolationQuality { get { nothing() } set {} }; public var data: UnsafeMutableRawPointer? { nil }
    public func draw(_ i: CGImage, in r: CGRect) {}; public func makeImage() -> CGImage? { nil }; public func setFillColor(_ c: CGColor) {}; public func fill(_ r: CGRect) {}; public func fillEllipse(in r: CGRect) {}; public func clip(to r: CGRect) {}; public func saveGState() {}; public func restoreGState() {}; public func translateBy(x: CGFloat, y: CGFloat) {}; public func scaleBy(x: CGFloat, y: CGFloat) {}
}
public typealias CFString = String
public typealias CFData = NSData
public typealias CFURL = NSURL
public typealias CFTypeRef = AnyObject
public typealias CFDictionary = NSDictionary
public final class CGImageSource {}
public func CGImageSourceCreateWithURL(_ u: Any, _ o: Any?) -> CGImageSource? { nil }
public func CGImageSourceCreateWithData(_ d: Any, _ o: Any?) -> CGImageSource? { nil }
public func CGImageSourceCreateThumbnailAtIndex(_ s: CGImageSource, _ i: Int, _ o: Any?) -> CGImage? { nil }
public func CGImageSourceCreateImageAtIndex(_ s: CGImageSource, _ i: Int, _ o: Any?) -> CGImage? { nil }
public func CGImageSourceCopyPropertiesAtIndex(_ s: CGImageSource, _ i: Int, _ o: Any?) -> CFDictionary? { nil }
public let kCGImageSourceThumbnailMaxPixelSize: CFString = "", kCGImageSourceShouldCacheImmediately: CFString = "", kCGImageSourceCreateThumbnailFromImageAlways: CFString = "", kCGImageSourceCreateThumbnailWithTransform: CFString = "", kCGImagePropertyPixelWidth: CFString = "", kCGImagePropertyPixelHeight: CFString = "", kCGImageSourceShouldCache: CFString = ""

public struct CATransform3D { public var m34: CGFloat = 0; public init() {} }
public let CATransform3DIdentity = CATransform3D()
public func CATransform3DMakeScale(_ x: CGFloat, _ y: CGFloat, _ z: CGFloat) -> CATransform3D { nothing() }
public func CATransform3DMakeTranslation(_ x: CGFloat, _ y: CGFloat, _ z: CGFloat) -> CATransform3D { nothing() }
public func CATransform3DMakeRotation(_ a: CGFloat, _ x: CGFloat, _ y: CGFloat, _ z: CGFloat) -> CATransform3D { nothing() }
public func CATransform3DTranslate(_ t: CATransform3D, _ x: CGFloat, _ y: CGFloat, _ z: CGFloat) -> CATransform3D { t }
public func CATransform3DScale(_ t: CATransform3D, _ x: CGFloat, _ y: CGFloat, _ z: CGFloat) -> CATransform3D { t }
public func CATransform3DRotate(_ t: CATransform3D, _ a: CGFloat, _ x: CGFloat, _ y: CGFloat, _ z: CGFloat) -> CATransform3D { t }
public func CATransform3DConcat(_ a: CATransform3D, _ b: CATransform3D) -> CATransform3D { a }
public func CACurrentMediaTime() -> CFTimeInterval { 0 }
public typealias CFTimeInterval = Double
public struct CALayerContentsGravity { public static let resize = CALayerContentsGravity(), resizeAspect = CALayerContentsGravity(), resizeAspectFill = CALayerContentsGravity(), center = CALayerContentsGravity() }
public struct CALayerContentsFilter { public static let linear = CALayerContentsFilter(), nearest = CALayerContentsFilter(), trilinear = CALayerContentsFilter() }
public struct CALayerCornerCurve { public static let continuous = CALayerCornerCurve(), circular = CALayerCornerCurve() }
public struct CACornerMask: OptionSet { public let rawValue: UInt; public init(rawValue: UInt) { self.rawValue = rawValue }; public static let layerMinXMinYCorner = CACornerMask(rawValue: 1), layerMaxXMinYCorner = CACornerMask(rawValue: 2), layerMinXMaxYCorner = CACornerMask(rawValue: 4), layerMaxXMaxYCorner = CACornerMask(rawValue: 8) }
public protocol CAAction {}
open class CALayer: NSObject {
    public override init() { super.init() }; public init(layer: Any) { super.init() }
    open var frame = CGRect.zero, bounds = CGRect.zero, position = CGPoint.zero, anchorPoint = CGPoint.zero, cornerRadius: CGFloat = 0, borderWidth: CGFloat = 0, borderColor: CGColor?, backgroundColor: CGColor?, opacity: Float = 1, isHidden = false, masksToBounds = false, contents: Any?, contentsScale: CGFloat = 1, contentsRect = CGRect.zero, contentsGravity = CALayerContentsGravity.resize, zPosition: CGFloat = 0, mask: CALayer?, sublayers: [CALayer]?, superlayer: CALayer?, transform = CATransform3D(), shadowOpacity: Float = 0, shadowRadius: CGFloat = 0, shadowOffset = CGSize.zero, shadowColor: CGColor?, shadowPath: CGPath?, cornerCurve = CALayerCornerCurve.circular, maskedCorners: CACornerMask = [], actions: [String: any CAAction]?, speed: Float = 1, beginTime: CFTimeInterval = 0, timeOffset: CFTimeInterval = 0, shouldRasterize = false, rasterizationScale: CGFloat = 1, allowsEdgeAntialiasing = false, isOpaque = false, magnificationFilter = CALayerContentsFilter.linear, minificationFilter = CALayerContentsFilter.linear, compositingFilter: Any?, filters: [Any]?, name: String?, drawsAsynchronously = false, sublayerTransform = CATransform3D(), allowsGroupOpacity = true
    open func addSublayer(_ l: CALayer) {}; open func insertSublayer(_ l: CALayer, at i: UInt32) {}; open func insertSublayer(_ l: CALayer, above o: CALayer?) {}; open func insertSublayer(_ l: CALayer, below o: CALayer?) {}; open func removeFromSuperlayer() {}; open func add(_ a: CAAnimation, forKey k: String?) {}; open func removeAnimation(forKey k: String) {}; open func removeAllAnimations() {}; open func animation(forKey k: String) -> CAAnimation? { nil }; open func animationKeys() -> [String]? { nil }; open func layoutSublayers() {}; open func setNeedsLayout() {}; open func setNeedsDisplay() {}; open func presentation() -> Self? { nil }; open func convertTime(_ t: CFTimeInterval, from l: CALayer?) -> CFTimeInterval { t }; open func setAffineTransform(_ t: CGAffineTransform) {}; open func layoutIfNeeded() {}; open func setValue(_ v: Any?, forKeyPath k: String) {}; open func draw(in c: CGContext) {}; open func render(in c: CGContext) {}
}
public struct CAGradientLayerType { public static let axial = CAGradientLayerType(), radial = CAGradientLayerType(), conic = CAGradientLayerType() }
open class CAGradientLayer: CALayer { open var colors: [Any]?, locations: [NSNumber]?, startPoint = CGPoint.zero, endPoint = CGPoint.zero, type = CAGradientLayerType.axial }
public struct CAShapeLayerLineCap { public static let round = CAShapeLayerLineCap(), butt = CAShapeLayerLineCap(), square = CAShapeLayerLineCap() }
public struct CAShapeLayerFillRule { public static let evenOdd = CAShapeLayerFillRule(), nonZero = CAShapeLayerFillRule() }
open class CAShapeLayer: CALayer { open var path: CGPath?, fillColor: CGColor?, strokeColor: CGColor?, lineWidth: CGFloat = 1, lineCap = CAShapeLayerLineCap.butt, strokeStart: CGFloat = 0, strokeEnd: CGFloat = 1, fillRule = CAShapeLayerFillRule.nonZero, lineDashPattern: [NSNumber]? }
open class CAReplicatorLayer: CALayer { open var instanceCount = 1, instanceDelay: CFTimeInterval = 0, instanceTransform = CATransform3D(), instanceAlphaOffset: Float = 0 }
open class CATextLayer: CALayer {}
open class CAMetalLayer: CALayer { open var drawableSize = CGSize.zero, framebufferOnly = false, wantsExtendedDynamicRangeContent = false }
public struct CAMediaTimingFunctionName { public static let linear = CAMediaTimingFunctionName(), easeIn = CAMediaTimingFunctionName(), easeOut = CAMediaTimingFunctionName(), easeInEaseOut = CAMediaTimingFunctionName(), `default` = CAMediaTimingFunctionName() }
public final class CAMediaTimingFunction { public init(name: CAMediaTimingFunctionName) {}; public init(controlPoints a: Float, _ b: Float, _ c: Float, _ d: Float) {} }
public struct CAMediaTimingFillMode { public static let forwards = CAMediaTimingFillMode(), backwards = CAMediaTimingFillMode(), both = CAMediaTimingFillMode(), removed = CAMediaTimingFillMode() }
public struct CAFrameRateRange { public init(minimum: Float, maximum: Float, preferred: Float? = nil) {}; public static let `default` = CAFrameRateRange(minimum: 0, maximum: 0) }
open class CAAnimation: NSObject { open func setValue(_ v: Any?, forKey k: String) {}; open var duration: CFTimeInterval = 0, repeatCount: Float = 0, autoreverses = false, beginTime: CFTimeInterval = 0, timeOffset: CFTimeInterval = 0, speed: Float = 1, fillMode = CAMediaTimingFillMode.removed, isRemovedOnCompletion = true, timingFunction: CAMediaTimingFunction?, preferredFrameRateRange = CAFrameRateRange.default }
open class CAPropertyAnimation: CAAnimation { open var keyPath: String?, isAdditive = false; public convenience init(keyPath: String?) { self.init() } }
open class CABasicAnimation: CAPropertyAnimation { open var fromValue: Any?, toValue: Any?, byValue: Any? }
public struct CAAnimationCalculationMode { public static let linear = CAAnimationCalculationMode(), cubic = CAAnimationCalculationMode(), discrete = CAAnimationCalculationMode(), paced = CAAnimationCalculationMode() }
open class CAKeyframeAnimation: CAPropertyAnimation { open var values: [Any]?, keyTimes: [NSNumber]?, timingFunctions: [CAMediaTimingFunction]?, calculationMode = CAAnimationCalculationMode.linear, path: CGPath? }
open class CASpringAnimation: CABasicAnimation { open var damping: CGFloat = 0, stiffness: CGFloat = 0, mass: CGFloat = 0 }
open class CAAnimationGroup: CAAnimation { open var animations: [CAAnimation]? }
public enum CATransaction { public static func begin() {}; public static func commit() {}; public static func setDisableActions(_ on: Bool) {}; public static func setAnimationDuration(_ d: CFTimeInterval) {}; public static func setAnimationTimingFunction(_ f: CAMediaTimingFunction?) {}; public static func setCompletionBlock(_ f: (() -> Void)?) {}; public static func flush() {} }
public final class CADisplayLink: NSObject { public init(target: Any, selector: Selector) { super.init() }; public func add(to r: RunLoop, forMode m: RunLoop.Mode) {}; public func invalidate() {}; public var isPaused = false, preferredFrameRateRange = CAFrameRateRange.default, timestamp: CFTimeInterval = 0, targetTimestamp: CFTimeInterval = 0, duration: CFTimeInterval = 0 }
extension NSNull: CAAction {}
public func NSSelectorFromString(_ s: String) -> Selector { Selector(s) }
extension NSObject { public func responds(to s: Selector!) -> Bool { false }; public func perform(_ s: Selector!, with o: Any!) -> Unmanaged<AnyObject>! { nil }; public class func responds(to s: Selector!) -> Bool { false }; public class func perform(_ s: Selector!, with o: Any!) -> Unmanaged<AnyObject>! { nil } }
public struct Selector: ExpressibleByStringLiteral { public init(_ s: String) {}; public init(stringLiteral: String) {} }
@discardableResult public func autoreleasepool<R>(invoking f: () throws -> R) rethrows -> R { try f() }

// MARK: - UIKit

public struct UIEdgeInsets: Equatable { public var top: CGFloat = 0, left: CGFloat = 0, bottom: CGFloat = 0, right: CGFloat = 0; public init() {}; public init(top: CGFloat, left: CGFloat, bottom: CGFloat, right: CGFloat) {}; public static let zero = UIEdgeInsets() }
extension CGRect { public func inset(by i: UIEdgeInsets) -> CGRect { self } }
open class UIColor: NSObject, @unchecked Sendable {
    public init(red: CGFloat, green: CGFloat, blue: CGFloat, alpha: CGFloat) { super.init() }; public init(white: CGFloat, alpha: CGFloat) { super.init() }; public init(_ c: Color) { super.init() }; public init(hue: CGFloat, saturation: CGFloat, brightness: CGFloat, alpha: CGFloat) { super.init() }; public init(patternImage: UIImage) { super.init() }; public init(cgColor: CGColor) { super.init() }
    public static let clear = UIColor(white: 0, alpha: 0), black = UIColor(white: 0, alpha: 0), white = UIColor(white: 0, alpha: 0), red = UIColor(white: 0, alpha: 0)
    open var cgColor: CGColor { nothing() }; open func withAlphaComponent(_ a: CGFloat) -> UIColor { self }; open func getHue(_ h: UnsafeMutablePointer<CGFloat>?, saturation: UnsafeMutablePointer<CGFloat>?, brightness: UnsafeMutablePointer<CGFloat>?, alpha: UnsafeMutablePointer<CGFloat>?) -> Bool { false }; open func getRed(_ h: UnsafeMutablePointer<CGFloat>?, green: UnsafeMutablePointer<CGFloat>?, blue: UnsafeMutablePointer<CGFloat>?, alpha: UnsafeMutablePointer<CGFloat>?) -> Bool { false }; open func setFill() {}; open func setStroke() {}
}
open class UIFont: NSObject {
    public struct Weight { public static let light = Weight(), regular = Weight(), medium = Weight(), semibold = Weight(), bold = Weight(), heavy = Weight(), black = Weight() }; public struct Width { public static let expanded = Width(), standard = Width(), condensed = Width() }
    public static func systemFont(ofSize s: CGFloat, weight: Weight = .regular) -> UIFont { nothing() }; public static func systemFont(ofSize s: CGFloat, weight: Weight, width: Width) -> UIFont { nothing() }; public static func monospacedDigitSystemFont(ofSize s: CGFloat, weight: Weight) -> UIFont { nothing() }; open var lineHeight: CGFloat { 0 }; open var capHeight: CGFloat { 0 }
}
public final class UIImageConfiguration {}
open class UIImage: NSObject, @unchecked Sendable {
    public enum Orientation { case up }; public enum RenderingMode { case alwaysTemplate, alwaysOriginal }
    public init?(named: String) {}; public init(cgImage: CGImage) { super.init() }; public init(cgImage: CGImage, scale: CGFloat, orientation: Orientation) { super.init() }; public init?(data: Data) {}; public init?(data: Data, scale: CGFloat) {}; public init?(systemName: String) {}; public init?(contentsOfFile: String) {}; public init(ciImage: CIImage) { super.init() }; public override init() { super.init() }
    open var size: CGSize { nothing() }; open var scale: CGFloat { 1 }; open var cgImage: CGImage? { nil }; open func draw(in r: CGRect) {}; open func preparingForDisplay() -> UIImage? { nil }; open func byPreparingForDisplay() async -> UIImage? { nil }; open func preparingThumbnail(of s: CGSize) -> UIImage? { nil }; open func jpegData(compressionQuality: CGFloat) -> Data? { nil }; open func pngData() -> Data? { nil }; open func withRenderingMode(_ m: RenderingMode) -> UIImage { self }; open func withTintColor(_ c: UIColor) -> UIImage { self }
    public struct SymbolConfiguration { public init(pointSize: CGFloat, weight: SymbolWeight = .regular) {} }; public enum SymbolWeight { case light, regular, medium, semibold, bold }; public convenience init?(systemName: String, withConfiguration c: SymbolConfiguration?) { self.init() }
}
@preconcurrency @MainActor open class UIResponder: NSObject { open var canBecomeFirstResponder: Bool { false }; open var keyCommands: [UIKeyCommand]? { nil }; open func pressesBegan(_ p: Set<UIPress>, with e: UIPressesEvent?) {}; public class var keyboardWillShowNotification: NSNotification.Name { nothing() }; public class var keyboardDidHideNotification: NSNotification.Name { nothing() }; public var isFirstResponder: Bool { false }; public class var keyboardWillHideNotification: NSNotification.Name { nothing() }; public override init() { super.init() }; open func resignFirstResponder() -> Bool { true }; open func becomeFirstResponder() -> Bool { true }; open var next: UIResponder? { nil } }
@MainActor public protocol UIContentView: NSObjectProtocol { var configuration: any UIContentConfiguration { get set } }
@MainActor public protocol UIContentConfiguration {}
extension UIContentConfiguration { @MainActor public func makeContentView() -> any UIView & UIContentView { nothing() } }
public struct UIBackgroundConfiguration { public static func clear() -> UIBackgroundConfiguration { UIBackgroundConfiguration() } }
@preconcurrency @MainActor open class UIView: UIResponder {
    public enum ContentMode { case scaleToFill, scaleAspectFit, scaleAspectFill, redraw, center, top, bottom, left, right }
    public struct AutoresizingMask: OptionSet { public let rawValue: UInt; public init(rawValue: UInt) { self.rawValue = rawValue }; public static let flexibleWidth = AutoresizingMask(rawValue: 1), flexibleHeight = AutoresizingMask(rawValue: 2) }
    public struct AnimationOptions: OptionSet { public let rawValue: UInt; public init(rawValue: UInt) { self.rawValue = rawValue }; public static let curveEaseOut = AnimationOptions(rawValue: 1), curveEaseInOut = AnimationOptions(rawValue: 2), curveLinear = AnimationOptions(rawValue: 4), beginFromCurrentState = AnimationOptions(rawValue: 8), allowUserInteraction = AnimationOptions(rawValue: 16), transitionCrossDissolve = AnimationOptions(rawValue: 32), `repeat` = AnimationOptions(rawValue: 64), autoreverse = AnimationOptions(rawValue: 128) }
    public init(frame: CGRect) { super.init() }; public required init?(coder: NSCoder) { super.init() }; public convenience override init() { self.init(frame: .zero) }
    open class var layerClass: AnyClass { CALayer.self }
    open var layer: CALayer { nothing() }; open var frame = CGRect.zero, bounds = CGRect.zero, center = CGPoint.zero, alpha: CGFloat = 1, isHidden = false, backgroundColor: UIColor?, clipsToBounds = false, isUserInteractionEnabled = true, contentMode = ContentMode.scaleToFill, transform = CGAffineTransform(), tintColor: UIColor!, isOpaque = true, tag = 0, autoresizingMask: AutoresizingMask = [], insetsLayoutMarginsFromSafeArea = true, preservesSuperviewLayoutMargins = false, layoutMargins = UIEdgeInsets.zero, semanticContentAttribute = UISemanticContentAttribute.unspecified, isMultipleTouchEnabled = false, isExclusiveTouch = false, accessibilityViewIsModal = false, isAccessibilityElement = false, accessibilityLabel: String?, accessibilityHint: String?, accessibilityValue: String?, accessibilityTraits: UIAccessibilityTraits = [], accessibilityElementsHidden = false, accessibilityElements: [Any]?, accessibilityIdentifier: String?, accessibilityFrameInContainerSpace = CGRect.zero, contentScaleFactor: CGFloat = 1, overrideUserInterfaceStyle = UIUserInterfaceStyle.unspecified, directionalLayoutMargins = NSDirectionalEdgeInsets.zero, maximumContentSizeCategory: UIContentSizeCategory?
    open var superview: UIView? { nil }; open var subviews: [UIView] { [] }; open var window: UIWindow? { nil }; open var safeAreaInsets: UIEdgeInsets { .zero }; open var intrinsicContentSize: CGSize { .zero }; open var traitCollection: UITraitCollection { nothing() }
    open func addSubview(_ v: UIView) {}; open func insertSubview(_ v: UIView, at i: Int) {}; open func insertSubview(_ v: UIView, belowSubview o: UIView) {}; open func insertSubview(_ v: UIView, aboveSubview o: UIView) {}; open func bringSubviewToFront(_ v: UIView) {}; open func sendSubviewToBack(_ v: UIView) {}; open func removeFromSuperview() {}; open func layoutSubviews() {}; open func setNeedsLayout() {}; open func layoutIfNeeded() {}; open func setNeedsDisplay() {}; open func draw(_ r: CGRect) {}; open func didMoveToWindow() {}; open func didMoveToSuperview() {}; open func willMove(toWindow w: UIWindow?) {}; open func sizeThatFits(_ s: CGSize) -> CGSize { s }; open func sizeToFit() {}; open func hitTest(_ p: CGPoint, with e: UIEvent?) -> UIView? { nil }; open func point(inside p: CGPoint, with e: UIEvent?) -> Bool { false }; open func convert(_ r: CGRect, to v: UIView?) -> CGRect { r }; open func convert(_ p: CGPoint, to v: UIView?) -> CGPoint { p }; open func convert(_ p: CGPoint, from v: UIView?) -> CGPoint { p }; open func convert(_ p: CGRect, from v: UIView?) -> CGRect { p }; open func addGestureRecognizer(_ g: UIGestureRecognizer) {}; open func removeGestureRecognizer(_ g: UIGestureRecognizer) {}; open func safeAreaInsetsDidChange() {}; open func traitCollectionDidChange(_ t: UITraitCollection?) {}; open func isDescendant(of v: UIView) -> Bool { false }; open func invalidateIntrinsicContentSize() {}; open func setContentHuggingPriority(_ p: UILayoutPriority, for a: NSLayoutConstraint.Axis) {}; open func setContentCompressionResistancePriority(_ p: UILayoutPriority, for a: NSLayoutConstraint.Axis) {}; open func drawHierarchy(in r: CGRect, afterScreenUpdates: Bool) -> Bool { true }; open func accessibilityActivate() -> Bool { false }; open func accessibilityScroll(_ d: UIAccessibilityScrollDirection) -> Bool { false }; open func snapshotView(afterScreenUpdates: Bool) -> UIView? { nil }
    public static func animate(withDuration d: TimeInterval, animations: @escaping () -> Void) {}; public static func animate(withDuration d: TimeInterval, animations: @escaping () -> Void, completion: ((Bool) -> Void)?) {}; public static func animate(withDuration d: TimeInterval, delay: TimeInterval, options: AnimationOptions = [], animations: @escaping () -> Void, completion: ((Bool) -> Void)? = nil) {}; public static func animate(withDuration d: TimeInterval, delay: TimeInterval, usingSpringWithDamping: CGFloat, initialSpringVelocity: CGFloat, options: AnimationOptions = [], animations: @escaping () -> Void, completion: ((Bool) -> Void)? = nil) {}; public static func performWithoutAnimation(_ f: () -> Void) {}; public static func transition(with v: UIView, duration: TimeInterval, options: AnimationOptions = [], animations: (() -> Void)?, completion: ((Bool) -> Void)? = nil) {}
}
public enum UIAccessibilityScrollDirection { case up, down, left, right, next, previous }
public struct UILayoutPriority { public static let required = UILayoutPriority(), defaultLow = UILayoutPriority(), defaultHigh = UILayoutPriority() }
public final class NSLayoutConstraint: NSObject { public enum Axis { case horizontal, vertical } }
public enum UISemanticContentAttribute { case unspecified, forceLeftToRight }
public struct NSDirectionalEdgeInsets { public static let zero = NSDirectionalEdgeInsets(); public init() {}; public init(top: CGFloat, leading: CGFloat, bottom: CGFloat, trailing: CGFloat) {} }
public struct UIContentSizeCategory { public static let large = UIContentSizeCategory() }
public final class UITraitCollection: NSObject { public var displayScale: CGFloat { 1 }; public var userInterfaceIdiom: UIUserInterfaceIdiom { .phone }; public var horizontalSizeClass: UIUserInterfaceSizeClass { .compact }}
public enum UIUserInterfaceSizeClass { case unspecified, compact, regular }
public enum UIUserInterfaceStyle { case unspecified, light, dark }
public struct UIAccessibilityTraits: OptionSet { public let rawValue: UInt64; public init(rawValue: UInt64) { self.rawValue = rawValue }; public static let button = UIAccessibilityTraits(rawValue: 1), selected = UIAccessibilityTraits(rawValue: 2), header = UIAccessibilityTraits(rawValue: 4), staticText = UIAccessibilityTraits(rawValue: 8), image = UIAccessibilityTraits(rawValue: 16), adjustable = UIAccessibilityTraits(rawValue: 32), allowsDirectInteraction = UIAccessibilityTraits(rawValue: 64), none: UIAccessibilityTraits = [] }
open class UIEvent: NSObject {}
@preconcurrency @MainActor public final class UITouch: NSObject { public func location(in v: UIView?) -> CGPoint { .zero }; public var view: UIView? { nil } }
public enum UIAccessibility { public static var isReduceMotionEnabled: Bool { false }; public static var isVoiceOverRunning: Bool { false }; public static var isReduceTransparencyEnabled: Bool { false }; public static let reduceMotionStatusDidChangeNotification = NotificationName(""), voiceOverStatusDidChangeNotification = NotificationName(""); public struct Notification { public static let announcement = Notification(), layoutChanged = Notification(), screenChanged = Notification() }; public static func post(notification: Notification, argument: Any?) {} }
public typealias NotificationName = Foundation.Notification.Name
@preconcurrency @MainActor open class UIImageView: UIView { public init(image: UIImage?) { super.init(frame: .zero) }; public override init(frame: CGRect) { super.init(frame: frame) }; public required init?(coder: NSCoder) { super.init(coder: coder) }; open var image: UIImage? }
public enum NSTextAlignment { case left, center, right, natural }
public enum NSLineBreakMode { case byWordWrapping, byCharWrapping, byClipping, byTruncatingHead, byTruncatingTail, byTruncatingMiddle }
@preconcurrency @MainActor open class UILabel: UIView { open var text: String?, font: UIFont!, textColor: UIColor!, numberOfLines = 1, textAlignment = NSTextAlignment.natural, lineBreakMode = NSLineBreakMode.byTruncatingTail, adjustsFontSizeToFitWidth = false, minimumScaleFactor: CGFloat = 0, attributedText: NSAttributedString?, shadowColor: UIColor?, allowsDefaultTighteningForTruncation = false }
@preconcurrency @MainActor open class UIWindow: UIView { public struct Level { public init(rawValue: CGFloat) {}; public static let normal = Level(rawValue: 0), alert = Level(rawValue: 0), statusBar = Level(rawValue: 0) }; public init(windowScene: UIWindowScene) { super.init(frame: .zero) }; public required init?(coder: NSCoder) { nil }; open var windowLevel = Level.normal, windowScene: UIWindowScene?, rootViewController: UIViewController?, isKeyWindow = false; open var screen: UIScreen { nothing() }; open var safeAreaLayoutGuide: Int { 0 } }
public protocol UIViewControllerTransitionCoordinator: AnyObject {}
@preconcurrency @MainActor open class UINavigationController: UIViewController { open var viewControllers: [UIViewController] = []; @discardableResult open func popViewController(animated: Bool) -> UIViewController? { nil } }
@preconcurrency @MainActor open class UIViewController: UIResponder { open var view: UIView!, presentedViewController: UIViewController?; open var children: [UIViewController] { [] }; public var transitionCoordinator: (any UIViewControllerTransitionCoordinator)? { nil }; open func setNeedsUpdateOfSupportedInterfaceOrientations() {}; open func present(_ v: UIViewController, animated: Bool, completion: (() -> Void)? = nil) {}; open func dismiss(animated: Bool, completion: (() -> Void)? = nil) {}; open func viewDidLoad() {}; open func setNeedsUpdateOfHomeIndicatorAutoHidden() {} }
@preconcurrency @MainActor public final class UIScreen: NSObject { public static var main: UIScreen { nothing() }; public static let modeDidChangeNotification = NSNotification.Name(""); public var preferredMode: UIScreenMode? { nil }; public var availableModes: [UIScreenMode] { [] }; public var currentMode: UIScreenMode?; public var bounds: CGRect { .zero }; public var nativeBounds: CGRect { .zero }; public var scale: CGFloat { 1 }; public var maximumFramesPerSecond: Int { 60 }; public var brightness: CGFloat = 1; public var isCaptured: Bool { false }}
public enum UIUserInterfaceIdiom { case phone, pad, tv, mac, unspecified }
public enum UIDeviceOrientation { case unknown, portrait, landscapeLeft, landscapeRight; public var isLandscape: Bool { false } }
@preconcurrency @MainActor public final class UIDevice: NSObject { public var identifierForVendor: UUID? { nil }; public static var current: UIDevice { nothing() }; public var userInterfaceIdiom: UIUserInterfaceIdiom { .phone }; public var systemVersion: String { "" }; public var model: String { "" }; public var name: String { "" }; public var orientation: UIDeviceOrientation { .portrait }; public var systemName: String { "" }; public static let orientationDidChangeNotification = Notification.Name(""); public func beginGeneratingDeviceOrientationNotifications() {} }
public enum UIInterfaceOrientation: Int { case unknown, portrait, portraitUpsideDown, landscapeRight, landscapeLeft; public var isLandscape: Bool { false }; public var isPortrait: Bool { true } }
public struct UIInterfaceOrientationMask: OptionSet { public let rawValue: UInt; public init(rawValue: UInt) { self.rawValue = rawValue }; public static let portrait = UIInterfaceOrientationMask(rawValue: 1), landscapeLeft = UIInterfaceOrientationMask(rawValue: 2), landscapeRight = UIInterfaceOrientationMask(rawValue: 4), landscape = UIInterfaceOrientationMask(rawValue: 6), allButUpsideDown = UIInterfaceOrientationMask(rawValue: 7), all = UIInterfaceOrientationMask(rawValue: 15) }
public final class UIScreenMode: NSObject { public var size: CGSize { .zero } }
@preconcurrency @MainActor open class UIScene: UIResponder { public class var willConnectNotification: NSNotification.Name { nothing() }; public class var didDisconnectNotification: NSNotification.Name { nothing() }; public enum ActivationState: Int { case unattached, foregroundActive, foregroundInactive, background }; public class ConnectionOptions { public var shortcutItem: UIApplicationShortcutItem? { nil } }; open var activationState: ActivationState { .background }; open var delegate: AnyObject?; open var session: UISceneSession { nothing() } }
@preconcurrency @MainActor public final class UIWindowScene: UIScene { public var windows: [UIWindow] { [] }; public var keyWindow: UIWindow? { nil }; public var interfaceOrientation: UIInterfaceOrientation { .portrait }; public var screen: UIScreen { nothing() }; public enum GeometryPreferences { public struct iOS { public init(interfaceOrientations: UIInterfaceOrientationMask) {} } }; public func requestGeometryUpdate(_ g: Geometry, errorHandler: ((any Error) -> Void)? = nil) {}; public struct Geometry { public static func iOS(interfaceOrientations: UIInterfaceOrientationMask) -> Geometry { nothing() } } }
public final class UISceneSession: NSObject { public var role: Role { Role() }; public struct Role: Equatable { public var rawValue: String { "" }; public static let windowApplication = Role(), windowExternalDisplayNonInteractive = Role() } }
public final class UISceneConfiguration: NSObject { public init(name: String?, sessionRole: UISceneSession.Role) { super.init() }; public var delegateClass: AnyClass?, sceneClass: AnyClass? }
public final class UIApplicationShortcutItem: NSObject { public var type: String { "" } }
@MainActor public protocol UISceneDelegate: AnyObject {}
@MainActor public protocol UIWindowSceneDelegate: UISceneDelegate {}
@MainActor public protocol UIApplicationDelegate: AnyObject {}
@preconcurrency @MainActor public final class UIApplication: UIResponder {
    public struct LaunchOptionsKey: Hashable {}; public enum State { case active, inactive, background }
    public static var shared: UIApplication { nothing() }; public var connectedScenes: Set<UIScene> { [] }; public var isIdleTimerDisabled = false; public var applicationState: State { .active }; public var delegate: (any UIApplicationDelegate)?
    @discardableResult public func sendAction(_ a: Selector, to t: Any?, from s: Any?, for e: UIEvent?) -> Bool { true }; public func open(_ u: URL, completionHandler: ((Bool) -> Void)? = nil) {}; public func canOpenURL(_ u: URL) -> Bool { true }; public func beginReceivingRemoteControlEvents() {}; public func beginBackgroundTask(withName: String? = nil, expirationHandler: (() -> Void)? = nil) -> UIBackgroundTaskIdentifier { nothing() }; public func endBackgroundTask(_ i: UIBackgroundTaskIdentifier) {}
    public static let openSettingsURLString = "", didEnterBackgroundNotification = Notification.Name(""), willEnterForegroundNotification = Notification.Name(""), didBecomeActiveNotification = Notification.Name(""), protectedDataDidBecomeAvailableNotification = Notification.Name(""), willResignActiveNotification = Notification.Name(""), didReceiveMemoryWarningNotification = Notification.Name(""), willTerminateNotification = Notification.Name("")
}
public struct UIBackgroundTaskIdentifier: Equatable { public static let invalid = UIBackgroundTaskIdentifier() }
public enum UIKeyboardType { case `default`, asciiCapable, numbersAndPunctuation, URL, numberPad, phonePad, namePhonePad, emailAddress, decimalPad, twitter, webSearch, asciiCapableNumberPad }
public struct UITextContentType { public static let username = UITextContentType(), password = UITextContentType(), URL = UITextContentType(), oneTimeCode = UITextContentType(), name = UITextContentType() }
@preconcurrency @MainActor open class UIGestureRecognizer: NSObject { open func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {}; open func canPrevent(_ other: UIGestureRecognizer) -> Bool { true }; open func canBePrevented(by other: UIGestureRecognizer) -> Bool { true }; public enum State { case possible, began, changed, ended, cancelled, failed }; public init(target: Any?, action: Selector?) { super.init() }; open var state = State.possible, cancelsTouchesInView = true, delegate: (any UIGestureRecognizerDelegate)?, isEnabled = true, delaysTouchesBegan = false, delaysTouchesEnded = true; open func location(in v: UIView?) -> CGPoint { .zero }; open var view: UIView? { nil }; open func require(toFail g: UIGestureRecognizer) {} }
@MainActor public protocol UIGestureRecognizerDelegate: AnyObject {}
@preconcurrency @MainActor open class UITapGestureRecognizer: UIGestureRecognizer { open var numberOfTapsRequired = 1, numberOfTouchesRequired = 1 }
@preconcurrency @MainActor open class UIPinchGestureRecognizer: UIGestureRecognizer { open var scale: CGFloat = 1; open var velocity: CGFloat { 0 }}
@preconcurrency @MainActor open class UIPanGestureRecognizer: UIGestureRecognizer { open func translation(in v: UIView?) -> CGPoint { .zero }; open func velocity(in v: UIView?) -> CGPoint { .zero }; open func setTranslation(_ p: CGPoint, in v: UIView?) {} }
@preconcurrency @MainActor open class UILongPressGestureRecognizer: UIGestureRecognizer { open var minimumPressDuration: TimeInterval = 0.5 }
@MainActor public protocol UIScrollViewDelegate: AnyObject {}
@preconcurrency @MainActor open class UIScrollView: UIView {
    public enum ContentInsetAdjustmentBehavior { case automatic, never, always }; public struct DecelerationRate { public static let fast = DecelerationRate(), normal = DecelerationRate() }; public enum KeyboardDismissMode { case none, onDrag, interactive }; public enum IndicatorStyle { case `default`, black, white }
    open var contentOffset = CGPoint.zero, contentSize = CGSize.zero, contentInset = UIEdgeInsets.zero, scrollIndicatorInsets = UIEdgeInsets.zero, verticalScrollIndicatorInsets = UIEdgeInsets.zero, horizontalScrollIndicatorInsets = UIEdgeInsets.zero, delegate: (any UIScrollViewDelegate)?, showsVerticalScrollIndicator = true, showsHorizontalScrollIndicator = true, isScrollEnabled = true, isPagingEnabled = false, bounces = true, alwaysBounceVertical = false, alwaysBounceHorizontal = false, isDirectionalLockEnabled = false, contentInsetAdjustmentBehavior = ContentInsetAdjustmentBehavior.automatic, decelerationRate = DecelerationRate.normal, keyboardDismissMode = KeyboardDismissMode.none, delaysContentTouches = true, canCancelContentTouches = true, scrollsToTop = true, indicatorStyle = IndicatorStyle.default, minimumZoomScale: CGFloat = 1, maximumZoomScale: CGFloat = 1, zoomScale: CGFloat = 1, clipsAccessibility = false
    open var adjustedContentInset: UIEdgeInsets { .zero }; open var isDragging: Bool { false }; open var isTracking: Bool { false }; open var isDecelerating: Bool { false }; open var panGestureRecognizer: UIPanGestureRecognizer { nothing() }; open func setContentOffset(_ p: CGPoint, animated: Bool) {}; open func scrollRectToVisible(_ r: CGRect, animated: Bool) {}; open func flashScrollIndicators() {}; open func touchesShouldCancel(in v: UIView) -> Bool { true }
}
@MainActor public protocol UITableViewDelegate: UIScrollViewDelegate {}
@MainActor public protocol UITableViewDataSource: AnyObject { func tableView(_ t: UITableView, numberOfRowsInSection s: Int) -> Int; func tableView(_ t: UITableView, cellForRowAt i: IndexPath) -> UITableViewCell }
@preconcurrency @MainActor open class UITableViewCell: UIView { public enum SelectionStyle { case none, `default` }; public enum CellStyle { case `default`, subtitle }; public init(style: CellStyle, reuseIdentifier: String?) { super.init(frame: .zero) }; public required init?(coder: NSCoder) { super.init(coder: coder) };  open var contentConfiguration: (any UIContentConfiguration)?, backgroundConfiguration: UIBackgroundConfiguration?, automaticallyUpdatesBackgroundConfiguration = true, automaticallyUpdatesContentConfiguration = true, selectionStyle = SelectionStyle.default; open var contentView: UIView { nothing() }; open func prepareForReuse() {} }
@preconcurrency @MainActor open class UITableView: UIScrollView {
    public enum Style { case plain, grouped }; public enum SeparatorStyle { case none, singleLine }; public enum ScrollPosition { case none, top, middle, bottom }; public enum RowAnimation { case none, automatic, fade }; public static let automaticDimension: CGFloat = -1
    public init(frame: CGRect, style: Style) { super.init(frame: frame) }; public required init?(coder: NSCoder) { super.init(coder: coder) }
    open var dataSource: (any UITableViewDataSource)?, rowHeight: CGFloat = 0, estimatedRowHeight: CGFloat = 0, separatorStyle = SeparatorStyle.none, sectionHeaderTopPadding: CGFloat = 0, sectionHeaderHeight: CGFloat = 0, sectionFooterHeight: CGFloat = 0, tableHeaderView: UIView?, tableFooterView: UIView?, allowsSelection = true, allowsFocus = true, indexPathsForVisibleRows: [IndexPath]?, visibleCells: [UITableViewCell] = [], insetsContentViewsToSafeArea = true, selfSizingInvalidation = SelfSizing.disabled, estimatedSectionHeaderHeight: CGFloat = 0, estimatedSectionFooterHeight: CGFloat = 0, cellLayoutMarginsFollowReadableWidth = false, isPrefetchingEnabled = true; public enum SelfSizing { case disabled, enabled, enabledIncludingConstraints }
    open func register(_ c: AnyClass?, forCellReuseIdentifier: String) {}; open func dequeueReusableCell(withIdentifier: String, for i: IndexPath) -> UITableViewCell { nothing() }; open func reloadData() {}; open func reloadRows(at p: [IndexPath], with a: RowAnimation) {}; open func reconfigureRows(at p: [IndexPath]) {}; open func scrollToRow(at i: IndexPath, at p: ScrollPosition, animated: Bool) {}; open func cellForRow(at i: IndexPath) -> UITableViewCell? { nil }; open func indexPathForRow(at p: CGPoint) -> IndexPath? { nil }; open func rectForRow(at i: IndexPath) -> CGRect { .zero }; open func numberOfRows(inSection s: Int) -> Int { 0 }; open func numberOfSections() -> Int { 1 }; open func indexPath(for c: UITableViewCell) -> IndexPath? { nil }; open func performBatchUpdates(_ f: (() -> Void)?, completion: ((Bool) -> Void)? = nil) {}
}
extension IndexPath { public init(row: Int, section: Int) { self.init() }; public var row: Int { 0 }; public var section: Int { 0 } }
@preconcurrency @MainActor open class UIControl: UIView { public struct Event: OptionSet { public let rawValue: UInt; public init(rawValue: UInt) { self.rawValue = rawValue }; public static let touchUpInside = Event(rawValue: 1), valueChanged = Event(rawValue: 2), touchDown = Event(rawValue: 4) }; open var isEnabled = true, isSelected = false, isHighlighted = false; open func sendActions(for e: Event) {}; open func addTarget(_ t: Any?, action: Selector, for e: Event) {} }
@preconcurrency @MainActor open class UISlider: UIControl { open var value: Float = 0, minimumValue: Float = 0, maximumValue: Float = 1, minimumTrackTintColor: UIColor?, maximumTrackTintColor: UIColor?; open func setValue(_ v: Float, animated: Bool) {} }
@preconcurrency @MainActor open class UIButton: UIControl { open var imageView: UIImageView? { nil } }
@preconcurrency @MainActor open class UIVisualEffectView: UIView { public init(effect: UIVisualEffect?) { super.init(frame: .zero) }; public required init?(coder: NSCoder) { super.init(coder: coder) }; open var contentView: UIView { nothing() }; open var effect: UIVisualEffect? }
open class UIVisualEffect: NSObject {}
open class UIBlurEffect: UIVisualEffect { public enum Style { case dark, systemUltraThinMaterialDark, systemThinMaterialDark }; public init(style: Style) { super.init() } }
@preconcurrency @MainActor public class UIFeedbackGenerator: NSObject { public func prepare() {} }
@preconcurrency @MainActor public final class UIImpactFeedbackGenerator: UIFeedbackGenerator { public enum FeedbackStyle { case light, medium, heavy, soft, rigid }; public init(style: FeedbackStyle) { super.init() }; public func impactOccurred() {}; public func impactOccurred(intensity: CGFloat) {} }
@preconcurrency @MainActor public final class UISelectionFeedbackGenerator: UIFeedbackGenerator { public override init() { super.init() }; public func selectionChanged() {} }
@preconcurrency @MainActor public final class UINotificationFeedbackGenerator: UIFeedbackGenerator { public enum FeedbackType { case success, warning, error }; public override init() { super.init() }; public func notificationOccurred(_ t: FeedbackType) {} }
public class UIBezierPath: NSObject { public var lineWidth: CGFloat = 1; open func stroke() {}; public override init() { super.init() }; public init(rect: CGRect) { super.init() }; public init(ovalIn: CGRect) { super.init() }; public init(roundedRect: CGRect, cornerRadius: CGFloat) { super.init() }; public var cgPath: CGPath { nothing() }; public func move(to p: CGPoint) {}; public func addLine(to p: CGPoint) {}; public func close() {}; public func append(_ p: UIBezierPath) {}; public func addClip() {}; public func fill() {}; public func addCurve(to p: CGPoint, controlPoint1: CGPoint, controlPoint2: CGPoint) {}; public var usesEvenOddFillRule = false; public func addArc(withCenter: CGPoint, radius: CGFloat, startAngle: CGFloat, endAngle: CGFloat, clockwise: Bool) {} }
public final class UIGraphicsImageRendererFormat { public init() {}; public static func `default`() -> UIGraphicsImageRendererFormat { nothing() }; public static func preferred() -> UIGraphicsImageRendererFormat { nothing() }; public var scale: CGFloat = 1, opaque = false }
public final class UIGraphicsImageRendererContext { public var cgContext: CGContext { nothing() }; public func fill(_ r: CGRect) {} }
public final class UIGraphicsImageRenderer { public init(size: CGSize) {}; public init(size: CGSize, format: UIGraphicsImageRendererFormat) {}; public init(bounds: CGRect) {}; public func image(actions: (UIGraphicsImageRendererContext) -> Void) -> UIImage { nothing() }; public func jpegData(withCompressionQuality: CGFloat, actions: (UIGraphicsImageRendererContext) -> Void) -> Data { nothing() } }
extension NSAttributedString { public struct Key: Hashable { public static let font = Key(), foregroundColor = Key(), kern = Key(), paragraphStyle = Key() } }
public final class UIPasteboard: NSObject { public static var general: UIPasteboard { nothing() }; public var string: String?; public var hasStrings: Bool { false }}

// MARK: - The rest

public struct UTType: Hashable { public init?(filenameExtension: String) {}; public init?(_ s: String) {}; init() {}; public static let movie = UTType(), item = UTType(), data = UTType(), text = UTType(), plainText = UTType(), m3uPlaylist = UTType(), xml = UTType() }
public final class CIImage { public init(cgImage: CGImage) {}; public init(cvPixelBuffer: CVPixelBuffer) {}; public var extent: CGRect { .zero }; public func transformed(by t: CGAffineTransform) -> CIImage { self }; public func cropped(to r: CGRect) -> CIImage { self }; public func clampedToExtent() -> CIImage { self }; public func applyingGaussianBlur(sigma: Double) -> CIImage { self }; public func applyingFilter(_ n: String, parameters: [String: Any] = [:]) -> CIImage { self } }
public final class CIContext { public init() {}; public init(options: [CIContextOption: Any]?) {}; public func createCGImage(_ i: CIImage, from r: CGRect) -> CGImage? { nil } }
public struct CIContextOption: Hashable { public static let useSoftwareRenderer = CIContextOption(), workingColorSpace = CIContextOption(), cacheIntermediates = CIContextOption(), priorityRequestLow = CIContextOption(), name = CIContextOption() }
public class CIFilter { public static func qrCodeGenerator() -> CIQRCodeGenerator { nothing() }; public var outputImage: CIImage? { nil } }
public final class CIQRCodeGenerator: CIFilter { public var message = Data(), correctionLevel = "" }
public struct CMAcceleration { public var x = 0.0, y = 0.0, z = 0.0 }; public struct CMAttitude { public var roll = 0.0, pitch = 0.0, yaw = 0.0 }; public final class CMDeviceMotion { public var gravity: CMAcceleration { nothing() }; public var attitude: CMAttitude { nothing() }}
public final class CMMotionManager: NSObject { public var isDeviceMotionAvailable: Bool { false }; public var isDeviceMotionActive: Bool { false }; public var deviceMotionUpdateInterval = 0.0; public var deviceMotion: CMDeviceMotion?; public func startDeviceMotionUpdates(to q: OperationQueue, withHandler: @escaping (CMDeviceMotion?, (any Error)?) -> Void) {}; public func startDeviceMotionUpdates() {}; public func stopDeviceMotionUpdates() {} }
public final class NWPath { public enum Status { case satisfied, unsatisfied, requiresConnection }; public var status: Status { .satisfied }; public var isExpensive: Bool { false }; public var isConstrained: Bool { false }; public struct Interface { public enum T { case other, wifi, cellular, wiredEthernet, loopback }; public var type: T { .other }; public var name: String { "" }}; public var availableInterfaces: [Interface] { [] }; public func usesInterfaceType(_ t: Interface.T) -> Bool { false } }
public final class NWPathMonitor { public init() {}; public var pathUpdateHandler: ((NWPath) -> Void)?; public var currentPath: NWPath { nothing() }; public func start(queue: DispatchQueue) {}; public func cancel() {} }
public func CFNetworkCopySystemProxySettings() -> Unmanaged<CFDictionary>? { nil }

public typealias OSStatus = Int32
public let errSecSuccess: OSStatus = 0, errSecItemNotFound: OSStatus = 0, errSecDuplicateItem: OSStatus = 0
public func SecItemUpdate(_ q: Any, _ a: Any) -> OSStatus { 0 }
public let errSecMissingEntitlement: Int32 = -34018
public let kSecClass: CFString = "", kSecClassGenericPassword: CFString = "", kSecAttrService: CFString = "", kSecAttrAccount: CFString = "", kSecValueData: CFString = "", kSecReturnData: CFString = "", kSecMatchLimit: CFString = "", kSecMatchLimitOne: CFString = "", kSecMatchLimitAll: CFString = "", kSecAttrAccessible: CFString = "", kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly: CFString = "", kSecAttrAccessibleAfterFirstUnlock: CFString = "", kSecAttrSynchronizable: CFString = "", kSecReturnAttributes: CFString = ""
public let kSecRandomDefault: OpaquePointer? = nil
public func SecItemAdd(_ q: Any, _ r: UnsafeMutablePointer<CFTypeRef?>?) -> OSStatus { 0 }
public func SecItemDelete(_ q: Any) -> OSStatus { 0 }
public func SecItemCopyMatching(_ q: Any, _ r: UnsafeMutablePointer<CFTypeRef?>?) -> OSStatus { 0 }
public func SecRandomCopyBytes(_ r: OpaquePointer?, _ n: Int, _ b: UnsafeMutableRawPointer) -> Int32 { 0 }

@MainActor public protocol UNUserNotificationCenterDelegate: AnyObject {}
public struct UNAuthorizationOptions: OptionSet { public let rawValue: UInt; public init(rawValue: UInt) { self.rawValue = rawValue }; public static let alert = UNAuthorizationOptions(rawValue: 1), sound = UNAuthorizationOptions(rawValue: 2), badge = UNAuthorizationOptions(rawValue: 4) }
public struct UNNotificationPresentationOptions: OptionSet { public let rawValue: UInt; public init(rawValue: UInt) { self.rawValue = rawValue }; public static let banner = UNNotificationPresentationOptions(rawValue: 1), sound = UNNotificationPresentationOptions(rawValue: 2), list = UNNotificationPresentationOptions(rawValue: 4) }
public final class UNNotificationSound { public static var `default`: UNNotificationSound { nothing() } }
public class UNNotificationContent: NSObject { public var body: String { get { "" } set {} }; public var title: String { get { "" } set {} }; public var userInfo: [AnyHashable: Any] { get { [:] } set {} }}
public class UNMutableNotificationContent: UNNotificationContent { public var sound: UNNotificationSound?, threadIdentifier = "" }
public class UNNotificationTrigger {}; public final class UNTimeIntervalNotificationTrigger: UNNotificationTrigger { public init(timeInterval: TimeInterval, repeats: Bool) {} }
public final class UNNotificationRequest { public init(identifier: String, content: UNNotificationContent, trigger: UNNotificationTrigger?) {}; public var identifier: String { "" }; public var content: UNNotificationContent { nothing() }; public var trigger: UNNotificationTrigger? { nil }}
public final class UNNotification { public var request: UNNotificationRequest { nothing() } }; public final class UNNotificationResponse { public var notification: UNNotification { nothing() }; public var actionIdentifier: String { "" }}
public final class UNUserNotificationCenter: @unchecked Sendable { public static func current() -> UNUserNotificationCenter { nothing() }; public var delegate: (any UNUserNotificationCenterDelegate)?; public func requestAuthorization(options: UNAuthorizationOptions = []) async throws -> Bool { true }; public func add(_ r: UNNotificationRequest) async throws {}; public func add(_ r: UNNotificationRequest, withCompletionHandler h: ((Error?) -> Void)?) {}; public func pendingNotificationRequests() async -> [UNNotificationRequest] { [] }; public func removePendingNotificationRequests(withIdentifiers i: [String]) {}; public func removeAllPendingNotificationRequests() {}; public func removeDeliveredNotifications(withIdentifiers i: [String]) {} }

public struct CMTime: Equatable, Comparable { public var value: CMTimeValue = 0, timescale: Int32 = 0; public init() {}; public init(seconds: Double, preferredTimescale: Int32) {}; public init(value: CMTimeValue, timescale: Int32) {}; public static let zero = CMTime(), invalid = CMTime(), positiveInfinity = CMTime(), negativeInfinity = CMTime(), indefinite = CMTime(); public var seconds: Double { 0 }; public var isValid: Bool { true }; public var isIndefinite: Bool { false }; public var isNumeric: Bool { true }; public static func < (a: CMTime, b: CMTime) -> Bool { false }; public static func + (a: CMTime, b: CMTime) -> CMTime { a }; public static func - (a: CMTime, b: CMTime) -> CMTime { a } }
public typealias CMTimeValue = Int64
public func CMTimeGetSeconds(_ t: CMTime) -> Double { 0 }
public struct CMTimeRange { public var start: CMTime { .zero }; public var duration: CMTime { .zero }; public var end: CMTime { .zero }; public init(start: CMTime, duration: CMTime) {}; public init(start: CMTime, end: CMTime) {} }
extension NSValue { public var timeRangeValue: CMTimeRange { nothing() }; public var timeValue: CMTime { nothing() }; public convenience init(time t: CMTime) { fatalError() } }
public final class CMSampleBuffer {}
public final class CVBuffer {}; public typealias CVPixelBuffer = CVBuffer
public struct CVPixelBufferLockFlags: OptionSet { public let rawValue: UInt64; public init(rawValue: UInt64) { self.rawValue = rawValue }; public static let readOnly = CVPixelBufferLockFlags(rawValue: 1) }
@discardableResult public func CVPixelBufferLockBaseAddress(_ b: CVPixelBuffer, _ f: CVPixelBufferLockFlags) -> Int32 { 0 }
@discardableResult public func CVPixelBufferUnlockBaseAddress(_ b: CVPixelBuffer, _ f: CVPixelBufferLockFlags) -> Int32 { 0 }

public struct AVLayerVideoGravity: Equatable { public static let resizeAspect = AVLayerVideoGravity(), resizeAspectFill = AVLayerVideoGravity(), resize = AVLayerVideoGravity() }
open class AVPlayerLayer: CALayer { public convenience init(player: AVPlayer?) { self.init() }; open var player: AVPlayer?, videoGravity = AVLayerVideoGravity.resizeAspect; open var isReadyForDisplay: Bool { false }; open var videoRect: CGRect { .zero } }
open class AVSampleBufferDisplayLayer: CALayer { public enum Status { case unknown, rendering, failed }; open var videoGravity = AVLayerVideoGravity.resizeAspect; open var status: Status { .unknown }; open var isReadyForMoreMediaData: Bool { true }; open func enqueue(_ b: CMSampleBuffer) {}; open func flush() {}; open func flushAndRemoveImage() {}; open var sampleBufferRenderer: AVSampleBufferVideoRenderer { nothing() } }
public final class AVVideoPerformanceMetrics: NSObject { public var totalNumberOfFrames: Int { 0 }; public var numberOfDroppedFrames: Int { 0 }; public var numberOfCorruptedFrames: Int { 0 } }
public final class AVSampleBufferVideoRenderer: NSObject { public func loadVideoPerformanceMetrics(completionHandler: @escaping @Sendable (AVVideoPerformanceMetrics?) -> Void) {} }
public class AVAsset: @unchecked Sendable { public func loadMediaSelectionGroup(for c: AVMediaCharacteristic) async throws -> AVMediaSelectionGroup? { nil } }
public final class AVURLAsset: AVAsset { public init(url: URL, options: [String: Any]? = nil) {}; public var url: URL { nothing() } }
public struct AVMediaCharacteristic { public static let audible = AVMediaCharacteristic(), legible = AVMediaCharacteristic(), visual = AVMediaCharacteristic() }
public final class AVMediaSelectionOption: NSObject { public var displayName: String { "" }; public var extendedLanguageTag: String? { nil }; public var locale: Locale? { nil }}
public final class AVMediaSelectionGroup: NSObject { public var options: [AVMediaSelectionOption] { [] }; public var defaultOption: AVMediaSelectionOption? { nil }; public var allowsEmptySelection: Bool { true }}
public final class AVMediaSelection { public func selectedMediaOption(in g: AVMediaSelectionGroup) -> AVMediaSelectionOption? { nil } }
public final class AVPlayerItemAccessLog { public final class Event { public var numberOfBytesTransferred: Int64 { 0 } }; public var events: [Event] { [] } }
public final class AVPlayerItemErrorLogEvent { public var errorStatusCode: Int { 0 }; public var errorComment: String? { nil }; public var errorDomain: String { "" }}; public final class AVPlayerItemErrorLog { public var events: [AVPlayerItemErrorLogEvent] { [] } }
@preconcurrency @MainActor public class AVPlayerItem: NSObject {
    public enum Status: Int { case unknown, readyToPlay, failed }; public init(asset: AVAsset) { super.init() }; public init(url: URL) { super.init() }
    public nonisolated var status: Status { .unknown }; public nonisolated var asset: AVAsset { nothing() }; public nonisolated var error: (any Error)? { nil }; public nonisolated var duration: CMTime { .zero }; public nonisolated var presentationSize: CGSize { .zero }; public nonisolated var currentMediaSelection: AVMediaSelection { nothing() }; public nonisolated var isPlaybackLikelyToKeepUp: Bool { true }; public nonisolated var isPlaybackBufferEmpty: Bool { false }; public nonisolated var loadedTimeRanges: [NSValue] { [] }; public nonisolated var seekableTimeRanges: [NSValue] { [] }; public nonisolated var tracks: [Int] { [] }; public var preferredForwardBufferDuration: TimeInterval = 0, canUseNetworkResourcesForLiveStreamingWhilePaused = false, preferredPeakBitRate = 0.0, audioTimePitchAlgorithm = AVAudioTimePitchAlgorithm.timeDomain
    public func select(_ o: AVMediaSelectionOption?, in g: AVMediaSelectionGroup) {}; public nonisolated func currentTime() -> CMTime { .zero }; public func seek(to t: CMTime, toleranceBefore: CMTime, toleranceAfter: CMTime, completionHandler: ((Bool) -> Void)?) {}; public func errorLog() -> AVPlayerItemErrorLog? { nil }; public func accessLog() -> AVPlayerItemAccessLog? { nil }
}
public struct AVAudioTimePitchAlgorithm { public static let timeDomain = AVAudioTimePitchAlgorithm(), spectral = AVAudioTimePitchAlgorithm(), varispeed = AVAudioTimePitchAlgorithm() }
extension Notification.Name { public static let AVPlayerItemDidPlayToEndTime = Notification.Name(""), AVPlayerItemFailedToPlayToEndTime = Notification.Name(""), AVPlayerItemPlaybackStalled = Notification.Name(""), NSProcessInfoPowerStateDidChange = Notification.Name("") }
@preconcurrency @MainActor public class AVPlayer: NSObject { public enum TimeControlStatus: Int { case paused, waitingToPlayAtSpecifiedRate, playing }; public enum ActionAtItemEnd { case advance, pause, none }; public override nonisolated init() { super.init() }; public init(playerItem: AVPlayerItem?) { super.init() }; public var rate: Float = 0, defaultRate: Float = 1, isMuted = false, volume: Float = 1, allowsExternalPlayback = true, automaticallyWaitsToMinimizeStalling = true, preventsDisplaySleepDuringVideoPlayback = true, actionAtItemEnd = ActionAtItemEnd.pause, usesExternalPlaybackWhileExternalScreenIsActive = false, audiovisualBackgroundPlaybackPolicy = AVPlayerAudiovisualBackgroundPlaybackPolicy.automatic; public var currentItem: AVPlayerItem? { nil }; public var timeControlStatus: TimeControlStatus { .paused }; public var isExternalPlaybackActive: Bool { false }; public var error: (any Error)? { nil }; public func play() {}; public func pause() {}; public func replaceCurrentItem(with i: AVPlayerItem?) {}; public func seek(to t: CMTime) {}; public func seek(to t: CMTime, toleranceBefore: CMTime, toleranceAfter: CMTime) {}; public func seek(to t: CMTime, toleranceBefore: CMTime, toleranceAfter: CMTime, completionHandler: @escaping (Bool) -> Void) {}; public func currentTime() -> CMTime { .zero }; public func addPeriodicTimeObserver(forInterval: CMTime, queue: DispatchQueue?, using: @escaping (CMTime) -> Void) -> Any { 0 }; public func removeTimeObserver(_ o: Any) {} }
public enum AVPlayerAudiovisualBackgroundPlaybackPolicy { case automatic, pauses, continuesIfPossible }
@preconcurrency @MainActor public final class AVQueuePlayer: AVPlayer { public func removeAllItems() {} }
@preconcurrency @MainActor public final class AVPlayerLooper: NSObject { public init(player: AVQueuePlayer, templateItem: AVPlayerItem) { super.init() }; public func disableLooping() {} }
public final class AVAudioSession: NSObject { public struct Category { public static let playback = Category(), ambient = Category() }; public struct Mode { public static let moviePlayback = Mode(), `default` = Mode() }; public struct CategoryOptions: OptionSet { public let rawValue: UInt; public init(rawValue: UInt) { self.rawValue = rawValue }; public static let mixWithOthers = CategoryOptions(rawValue: 1), allowAirPlay = CategoryOptions(rawValue: 2) }; public struct SetActiveOptions: OptionSet { public let rawValue: UInt; public init(rawValue: UInt) { self.rawValue = rawValue }; public static let notifyOthersOnDeactivation = SetActiveOptions(rawValue: 1) }; public enum RouteSharingPolicy { case `default`, longFormVideo }; public enum InterruptionType: UInt { case began, ended }; public enum RouteChangeReason: UInt { case unknown, newDeviceAvailable, oldDeviceUnavailable }; public struct InterruptionOptions: OptionSet { public let rawValue: UInt; public init(rawValue: UInt) { self.rawValue = rawValue }; public static let shouldResume = InterruptionOptions(rawValue: 1) }
    public static func sharedInstance() -> AVAudioSession { nothing() }; public func setCategory(_ c: Category, mode: Mode = .default, options: CategoryOptions = []) throws {}; public func setCategory(_ c: Category, mode: Mode, policy: RouteSharingPolicy, options: CategoryOptions = []) throws {}; public func setActive(_ on: Bool, options: SetActiveOptions = []) throws {}; public var outputVolume: Float { 1 }; public var outputLatency: TimeInterval { 0 }; public static let interruptionNotification = Notification.Name(""), routeChangeNotification = Notification.Name(""), mediaServicesWereResetNotification = Notification.Name("") }
public let AVAudioSessionInterruptionTypeKey = "", AVAudioSessionInterruptionOptionKey = "", AVAudioSessionRouteChangeReasonKey = "", AVAudioSessionInterruptionReasonKey = "", AVAudioSessionRouteChangePreviousRouteKey = "", AVSampleBufferAudioRendererFlushTimeKey = ""
public final class AVAudioSessionRouteDescription: NSObject { public var outputs: [AVAudioSessionPortDescription] { [] } }
public final class AVAudioSessionPortDescription: NSObject { public var portType: AVAudioSession.Port { .builtInSpeaker } }
extension AVAudioSession { public struct Port: Equatable { let n: Int; public static let builtInSpeaker = Port(n: 0), builtInReceiver = Port(n: 1) } }
extension Notification.Name { public static let AVSampleBufferAudioRendererWasFlushedAutomatically = Notification.Name("") }
public enum AVMediaType { case video, audio }
public enum AVCaptureVideoOrientation: Int { case portrait = 1, portraitUpsideDown, landscapeRight, landscapeLeft }
public final class AVCaptureDevice: NSObject { public enum AuthorizationStatus { case notDetermined, restricted, denied, authorized }; public static func `default`(for t: AVMediaType) -> AVCaptureDevice? { nil }; public static func authorizationStatus(for t: AVMediaType) -> AuthorizationStatus { .denied }; public static func requestAccess(for t: AVMediaType) async -> Bool { true }; public func lockForConfiguration() throws {}; public func unlockForConfiguration() {}; public var videoZoomFactor: CGFloat = 1; public var maxAvailableVideoZoomFactor: CGFloat { 1 }}
public class AVCaptureInput: NSObject {}; public class AVCaptureOutput: NSObject {}
public final class AVCaptureDeviceInput: AVCaptureInput { public init(device: AVCaptureDevice) throws {} }
public final class AVCaptureConnection: NSObject { public func isVideoRotationAngleSupported(_ a: CGFloat) -> Bool { true }; public var videoRotationAngle: CGFloat = 0; public var isVideoOrientationSupported: Bool { true }; public var videoOrientation = AVCaptureVideoOrientation.portrait}
public class AVMetadataObject: NSObject { public struct ObjectType: Hashable { public static let qr = ObjectType() } }; public final class AVMetadataMachineReadableCodeObject: AVMetadataObject { public var stringValue: String? { nil } }
@MainActor public protocol AVCaptureMetadataOutputObjectsDelegate: AnyObject {}
public final class AVCaptureMetadataOutput: AVCaptureOutput { public func setMetadataObjectsDelegate(_ d: (any AVCaptureMetadataOutputObjectsDelegate)?, queue: DispatchQueue?) {}; public var availableMetadataObjectTypes: [AVMetadataObject.ObjectType] { [] }; public var metadataObjectTypes: [AVMetadataObject.ObjectType]!}
public final class AVCaptureSession: NSObject { public struct Preset { public static let hd1920x1080 = Preset(), high = Preset() }; public override init() { super.init() }; public var automaticallyConfiguresApplicationAudioSession = true; public var sessionPreset = Preset.high; public var isRunning: Bool { false }; public func beginConfiguration() {}; public func commitConfiguration() {}; public func canSetSessionPreset(_ p: Preset) -> Bool { true }; public func canAddInput(_ i: AVCaptureInput) -> Bool { true }; public func canAddOutput(_ i: AVCaptureOutput) -> Bool { true }; public func addInput(_ i: AVCaptureInput) {}; public func addOutput(_ i: AVCaptureOutput) {}; public func startRunning() {}; public func stopRunning() {} }
public final class AVCaptureVideoPreviewLayer: CALayer { public var session: AVCaptureSession?, videoGravity = AVLayerVideoGravity.resizeAspect; public var connection: AVCaptureConnection? { nil } }
@preconcurrency @MainActor public final class AVRoutePickerView: UIView { public var activeTintColor: UIColor!, prioritizesVideoDevices = false }
@MainActor public protocol AVPictureInPictureControllerDelegate: AnyObject {}
public protocol AVPictureInPictureSampleBufferPlaybackDelegate: AnyObject {}
public final class AVPictureInPictureController: NSObject { public struct ContentSource { public init(playerLayer: AVPlayerLayer) {}; public init(sampleBufferDisplayLayer: AVSampleBufferDisplayLayer, playbackDelegate: any AVPictureInPictureSampleBufferPlaybackDelegate) {} }; public init(contentSource: ContentSource) { super.init() }; public init?(playerLayer: AVPlayerLayer) { nil }; public static func isPictureInPictureSupported() -> Bool { true }; public var delegate: (any AVPictureInPictureControllerDelegate)?, canStartPictureInPictureAutomaticallyFromInline = false, requiresLinearPlayback = false, contentSource: ContentSource?; public var isPictureInPictureActive: Bool { false }; public var isPictureInPicturePossible: Bool { true }; public var isPictureInPictureSuspended: Bool { false }; public func startPictureInPicture() {}; public func stopPictureInPicture() {}; public func invalidatePlaybackState() {} }
@preconcurrency @MainActor public final class MPVolumeView: UIView { public var showsRouteButton = true }
public let MPMediaItemPropertyTitle = "", MPMediaItemPropertyArtist = "", MPMediaItemPropertyArtwork = "", MPMediaItemPropertyPlaybackDuration = "", MPNowPlayingInfoPropertyPlaybackRate = "", MPNowPlayingInfoPropertyElapsedPlaybackTime = "", MPNowPlayingInfoPropertyIsLiveStream = "", MPNowPlayingInfoPropertyMediaType = "", MPMediaItemPropertyAlbumTitle = "", MPNowPlayingInfoPropertyDefaultPlaybackRate = ""
public enum MPNowPlayingInfoMediaType: UInt { case none, audio, video }
public final class MPMediaItemArtwork { public init(boundsSize: CGSize, requestHandler: @escaping (CGSize) -> UIImage) {} }
public enum MPNowPlayingPlaybackState { case unknown, playing, paused, stopped }
public final class MPNowPlayingInfoCenter { public static func `default`() -> MPNowPlayingInfoCenter { nothing() }; public var nowPlayingInfo: [String: Any]?, playbackState = MPNowPlayingPlaybackState.unknown }
public class MPRemoteCommandEvent {}; public final class MPChangePlaybackPositionCommandEvent: MPRemoteCommandEvent { public var positionTime: TimeInterval { 0 } }
public enum MPRemoteCommandHandlerStatus { case success, commandFailed, noSuchContent, noActionableNowPlayingItem }
public class MPRemoteCommand { public var isEnabled = true; public func addTarget(handler: @escaping (MPRemoteCommandEvent) -> MPRemoteCommandHandlerStatus) -> Any { 0 }; public func removeTarget(_ t: Any?) {} }
public final class MPSkipIntervalCommand: MPRemoteCommand { public var preferredIntervals: [NSNumber] = [] }
public final class MPRemoteCommandCenter { public static func shared() -> MPRemoteCommandCenter { nothing() }; public let playCommand = MPRemoteCommand(), pauseCommand = MPRemoteCommand(), togglePlayPauseCommand = MPRemoteCommand(), nextTrackCommand = MPRemoteCommand(), previousTrackCommand = MPRemoteCommand(), changePlaybackPositionCommand = MPRemoteCommand(), stopCommand = MPRemoteCommand(), skipForwardCommand = MPSkipIntervalCommand(), skipBackwardCommand = MPSkipIntervalCommand() }

// MARK: - Unpacking and encryption

public struct compression_stream { public init(dst_ptr: UnsafeMutablePointer<UInt8>, dst_size: Int, src_ptr: UnsafePointer<UInt8>, src_size: Int, state: UnsafeMutableRawPointer?) { fatalError() }; public var dst_ptr: UnsafeMutablePointer<UInt8>; public var dst_size: Int; public var src_ptr: UnsafePointer<UInt8>; public var src_size: Int; public var state: UnsafeMutableRawPointer? }
public struct compression_stream_flags { public let rawValue: Int32 }
public struct compression_status: Equatable { let n: Int }; public struct compression_algorithm {}; public struct compression_stream_operation {}
public let COMPRESSION_STREAM_DECODE = compression_stream_operation(), COMPRESSION_ZLIB = compression_algorithm(), COMPRESSION_STATUS_ERROR = compression_status(n: 0), COMPRESSION_STATUS_OK = compression_status(n: 1), COMPRESSION_STATUS_END = compression_status(n: 2), COMPRESSION_STREAM_FINALIZE = compression_stream_flags(rawValue: 1)
public func compression_stream_init(_ s: UnsafeMutablePointer<compression_stream>, _ a: compression_stream_operation, _ b: compression_algorithm) -> compression_status { nothing() }
public func compression_stream_process(_ s: UnsafeMutablePointer<compression_stream>, _ f: Int32) -> compression_status { nothing() }
@discardableResult public func compression_stream_destroy(_ s: UnsafeMutablePointer<compression_stream>) -> compression_status { nothing() }
public func CFBooleanGetTypeID() -> UInt { 0 }
public func CFGetTypeID(_ n: Any) -> UInt { 0 }
public struct SymmetricKeySize { public static let bits128 = SymmetricKeySize(), bits256 = SymmetricKeySize() }
public struct SymmetricKey: Sendable { public init<D: ContiguousBytes>(data: D) {}; public init(size: SymmetricKeySize) {}; public func withUnsafeBytes<R>(_ f: (UnsafeRawBufferPointer) throws -> R) rethrows -> R { try f(UnsafeRawBufferPointer(start: nil, count: 0)) } }
public struct HashDigest: Sequence, ContiguousBytes { public func makeIterator() -> IndexingIterator<[UInt8]> { [].makeIterator() }; public func withUnsafeBytes<R>(_ f: (UnsafeRawBufferPointer) throws -> R) rethrows -> R { try f(UnsafeRawBufferPointer(start: nil, count: 0)) } }
public protocol HashFunction { init(); static func hash<D: DataProtocol>(data: D) -> HashDigest; mutating func update<D: DataProtocol>(data: D); func finalize() -> HashDigest }
extension HashFunction { public static func hash<D: DataProtocol>(data: D) -> HashDigest { nothing() }; public mutating func update<D: DataProtocol>(data: D) {}; public func finalize() -> HashDigest { nothing() } }
public struct SHA256: HashFunction { public init() {} }
public enum Insecure { public struct SHA1: HashFunction { public init() {} }; public struct MD5: HashFunction { public init() {} } }
public enum AES { public enum GCM { public struct Nonce: Sequence, ContiguousBytes { public func makeIterator() -> IndexingIterator<[UInt8]> { [UInt8]().makeIterator() }; public func withUnsafeBytes<R>(_ f: (UnsafeRawBufferPointer) throws -> R) rethrows -> R { try f(UnsafeRawBufferPointer(start: nil, count: 0)) }; public init() {}; public init<D: DataProtocol>(data: D) throws {} }; public struct SealedBox { public init<D: DataProtocol>(combined: D) throws {}; public init<C: DataProtocol, T: DataProtocol>(nonce: Nonce, ciphertext: C, tag: T) throws {}; public var combined: Data? { nil }; public var ciphertext: Data { Data() }; public var tag: Data { Data() }; public var nonce: Nonce { Nonce() } }
    public static func seal<P: DataProtocol>(_ p: P, using k: SymmetricKey, nonce: Nonce? = nil) throws -> SealedBox { nothing() }; public static func open(_ b: SealedBox, using k: SymmetricKey) throws -> Data { nothing() }; public static func seal<P: DataProtocol, A: DataProtocol>(_ p: P, using k: SymmetricKey, nonce: Nonce? = nil, authenticating: A) throws -> SealedBox { nothing() }; public static func open<A: DataProtocol>(_ b: SealedBox, using k: SymmetricKey, authenticating: A) throws -> Data { nothing() } } }
public struct SharedSecret { public func hkdfDerivedSymmetricKey<H: HashFunction, S: DataProtocol, I: DataProtocol>(using h: H.Type, salt: S, sharedInfo: I, outputByteCount: Int) -> SymmetricKey { nothing() } }
public enum P256 { public enum KeyAgreement { public struct PublicKey { public init<D: ContiguousBytes>(x963Representation: D) throws {}; public init<D: ContiguousBytes>(rawRepresentation: D) throws {}; public var x963Representation: Data { Data() }; public var rawRepresentation: Data { Data() } }
    public struct PrivateKey { public init() {}; public init<D: ContiguousBytes>(rawRepresentation: D) throws {}; public var publicKey: PublicKey { nothing() }; public var rawRepresentation: Data { Data() }; public func sharedSecretFromKeyAgreement(with k: PublicKey) throws -> SharedSecret { nothing() } } } }

// MARK: - Sound and pictures piece by piece, and VLC

public final class CVPixelBufferPool {}
public struct CMSampleTimingInfo { public init(duration: CMTime, presentationTimeStamp: CMTime, decodeTimeStamp: CMTime) {} }
public struct CMVideoDimensions { public var width: Int32 = 0; public var height: Int32 = 0; public init() {}; public init(width: Int32, height: Int32) {} }
public typealias OSType = UInt32; public typealias CVReturn = Int32
public let kCVReturnSuccess: CVReturn = 0, kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange: OSType = 0, kCVPixelFormatType_420YpCbCr8BiPlanarFullRange: OSType = 0, kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange: OSType = 0, kCVPixelFormatType_420YpCbCr10BiPlanarFullRange: OSType = 0, kCVPixelFormatType_32BGRA: OSType = 0
public let kCVPixelBufferPixelFormatTypeKey: CFString = "", kCVPixelBufferWidthKey: CFString = "", kCVPixelBufferHeightKey: CFString = "", kCVPixelBufferIOSurfacePropertiesKey: CFString = ""
@discardableResult public func CVPixelBufferPoolCreate(_ a: Any?, _ b: Any?, _ attrs: Any?, _ out: UnsafeMutablePointer<CVPixelBufferPool?>) -> CVReturn { 0 }
@discardableResult public func CVPixelBufferPoolCreatePixelBuffer(_ a: Any?, _ p: CVPixelBufferPool, _ out: UnsafeMutablePointer<CVPixelBuffer?>) -> CVReturn { 0 }
public func CVPixelBufferGetBaseAddressOfPlane(_ b: CVPixelBuffer, _ i: Int) -> UnsafeMutableRawPointer? { nil }
public func CVPixelBufferGetBytesPerRowOfPlane(_ b: CVPixelBuffer, _ i: Int) -> Int { 0 }
public func CVPixelBufferGetWidth(_ b: CVPixelBuffer) -> Int { 0 }
public func CVPixelBufferGetHeight(_ b: CVPixelBuffer) -> Int { 0 }
public func CVPixelBufferGetDataSize(_ b: CVPixelBuffer) -> Int { 0 }
public func os_proc_available_memory() -> Int { 0 }
public func CVPixelBufferGetWidthOfPlane(_ b: CVPixelBuffer, _ i: Int) -> Int { 0 }
public func CVPixelBufferGetHeightOfPlane(_ b: CVPixelBuffer, _ i: Int) -> Int { 0 }
public func CVPixelBufferGetPlaneCount(_ b: CVPixelBuffer) -> Int { 0 }
public func CVPixelBufferGetPixelFormatType(_ b: CVPixelBuffer) -> OSType { 0 }
public class CMFormatDescription {}; public typealias CMVideoFormatDescription = CMFormatDescription; public typealias CMAudioFormatDescription = CMFormatDescription; public final class CMBlockBuffer {}
@discardableResult public func CMVideoFormatDescriptionCreateForImageBuffer(allocator: Any?, imageBuffer: CVPixelBuffer, formatDescriptionOut: UnsafeMutablePointer<CMVideoFormatDescription?>) -> OSStatus { 0 }
public typealias AudioFormatFlags = UInt32; public typealias AudioFormatID = UInt32
public struct AudioStreamBasicDescription { public init(mSampleRate: Float64, mFormatID: AudioFormatID, mFormatFlags: AudioFormatFlags, mBytesPerPacket: UInt32, mFramesPerPacket: UInt32, mBytesPerFrame: UInt32, mChannelsPerFrame: UInt32, mBitsPerChannel: UInt32, mReserved: UInt32) {} }
public let kAudioFormatLinearPCM: AudioFormatID = 0, kAudioFormatFlagIsFloat: AudioFormatFlags = 1, kAudioFormatFlagIsPacked: AudioFormatFlags = 8
@discardableResult public func CMAudioFormatDescriptionCreate(allocator: Any?, asbd: UnsafePointer<AudioStreamBasicDescription>, layoutSize: Int, layout: UnsafeRawPointer?, magicCookieSize: Int, magicCookie: UnsafeRawPointer?, extensions: Any?, formatDescriptionOut: UnsafeMutablePointer<CMAudioFormatDescription?>) -> OSStatus { 0 }
@discardableResult public func CMBlockBufferCreateWithMemoryBlock(allocator: Any?, memoryBlock: UnsafeMutableRawPointer?, blockLength: Int, blockAllocator: Any?, customBlockSource: UnsafeRawPointer?, offsetToData: Int, dataLength: Int, flags: UInt32, blockBufferOut: UnsafeMutablePointer<CMBlockBuffer?>) -> OSStatus { 0 }
public func CMBlockBufferReplaceDataBytes(with p: UnsafeRawPointer, blockBuffer: CMBlockBuffer, offsetIntoDestination: Int, dataLength: Int) -> OSStatus { 0 }
@discardableResult public func CMSampleBufferCreateReadyWithImageBuffer(allocator: Any?, imageBuffer: CVPixelBuffer, formatDescription: CMVideoFormatDescription, sampleTiming: UnsafePointer<CMSampleTimingInfo>, sampleBufferOut: UnsafeMutablePointer<CMSampleBuffer?>) -> OSStatus { 0 }
@discardableResult public func CMSampleBufferCreate(allocator: Any?, dataBuffer: CMBlockBuffer?, dataReady: Bool, makeDataReadyCallback: Any?, refcon: UnsafeMutableRawPointer?, formatDescription: CMFormatDescription?, sampleCount: Int, sampleTimingEntryCount: Int, sampleTimingArray: UnsafePointer<CMSampleTimingInfo>?, sampleSizeEntryCount: Int, sampleSizeArray: UnsafePointer<Int>?, sampleBufferOut: UnsafeMutablePointer<CMSampleBuffer?>) -> OSStatus { 0 }
public protocol AVQueuedSampleBufferRendering: AnyObject { var isReadyForMoreMediaData: Bool { get }; func enqueue(_ b: CMSampleBuffer); func flush() }
extension AVSampleBufferDisplayLayer: AVQueuedSampleBufferRendering {}
public enum AVQueuedSampleBufferRenderingStatus: Int { case unknown, rendering, failed }
public final class AVSampleBufferAudioRenderer: NSObject, AVQueuedSampleBufferRendering { public var isReadyForMoreMediaData: Bool { true }; public func enqueue(_ b: CMSampleBuffer) {}; public func flush() {}; public var status: AVQueuedSampleBufferRenderingStatus { .unknown }; public var error: (any Error)? { nil }; public var volume: Float = 1; public var isMuted = false; public var audioTimePitchAlgorithm = AVAudioTimePitchAlgorithm.timeDomain; public var allowedAudioSpatializationFormats = 0 }
public final class AVSampleBufferRenderSynchronizer: NSObject { public var rate: Float = 0; public func setRate(_ r: Float, time: CMTime) {}; public func currentTime() -> CMTime { .zero }; public func addRenderer(_ r: any AVQueuedSampleBufferRendering) {}; public func removeRenderer(_ r: any AVQueuedSampleBufferRendering, at t: CMTime, completionHandler: ((Bool) -> Void)? = nil) {}; public var delaysRateChangeUntilHasSufficientMediaData = true }

// The phone's own decoder
public enum CVAttachmentMode { case shouldPropagate, shouldNotPropagate }
public func CVBufferSetAttachment(_ b: CVBuffer, _ k: CFString, _ v: Any, _ m: CVAttachmentMode) {}
public let kCVImageBufferTransferFunctionKey: CFString = "", kCVImageBufferTransferFunction_ITU_R_2100_HLG: CFString = "", kCVImageBufferTransferFunction_SMPTE_ST_2084_PQ: CFString = "", kCVImageBufferMasteringDisplayColorVolumeKey: CFString = "", kCVImageBufferContentLightLevelInfoKey: CFString = ""
public final class VTDecompressionSession {}
public struct VTDecodeFrameFlags: OptionSet { public let rawValue: UInt32; public init(rawValue: UInt32) { self.rawValue = rawValue }; public static let _EnableAsynchronousDecompression = VTDecodeFrameFlags(rawValue: 1) }
public struct VTDecodeInfoFlags: OptionSet { public let rawValue: UInt32; public init(rawValue: UInt32) { self.rawValue = rawValue } }
public let noErr: OSStatus = 0, kCFBooleanTrue: Bool! = true, kCMBlockBufferAssureMemoryNowFlag: UInt32 = 1, kVTDecompressionPropertyKey_RealTime: CFString = ""
public let kVTInvalidSessionErr: OSStatus = 0, kVTVideoDecoderMalfunctionErr: OSStatus = 0, kVTVideoDecoderNotAvailableNowErr: OSStatus = 0, kVTCouldNotCreateInstanceErr: OSStatus = 0, kVTVideoDecoderUnsupportedDataFormatErr: OSStatus = 0, kVTCouldNotFindVideoDecoderErr: OSStatus = 0
public typealias VTDecompressionOutputHandler = (OSStatus, VTDecodeInfoFlags, CVPixelBuffer?, CMTime, CMTime) -> Void
public func VTDecompressionSessionCreate(allocator: Any?, formatDescription: CMVideoFormatDescription, decoderSpecification: CFDictionary?, imageBufferAttributes: CFDictionary?, outputCallback: UnsafePointer<Int>?, decompressionSessionOut: UnsafeMutablePointer<VTDecompressionSession?>) -> OSStatus { 0 }
@discardableResult public func VTSessionSetProperty(_ s: VTDecompressionSession, key: CFString, value: Any?) -> OSStatus { 0 }
public func VTDecompressionSessionCanAcceptFormatDescription(_ s: VTDecompressionSession, formatDescription: CMFormatDescription) -> Bool { false }
@discardableResult public func VTDecompressionSessionWaitForAsynchronousFrames(_ s: VTDecompressionSession) -> OSStatus { 0 }
public func VTDecompressionSessionInvalidate(_ s: VTDecompressionSession) {}
public func VTDecompressionSessionDecodeFrame(_ s: VTDecompressionSession, sampleBuffer: CMSampleBuffer, flags: VTDecodeFrameFlags, infoFlagsOut: UnsafeMutablePointer<VTDecodeInfoFlags>?, outputHandler: @escaping VTDecompressionOutputHandler) -> OSStatus { 0 }
public func CMVideoFormatDescriptionCreateFromHEVCParameterSets(allocator: Any?, parameterSetCount: Int, parameterSetPointers: UnsafePointer<UnsafePointer<UInt8>>, parameterSetSizes: UnsafePointer<Int>, nalUnitHeaderLength: Int32, extensions: CFDictionary?, formatDescriptionOut: UnsafeMutablePointer<CMFormatDescription?>) -> OSStatus { 0 }
public func CMSampleBufferCreateReady(allocator: Any?, dataBuffer: CMBlockBuffer?, formatDescription: CMFormatDescription?, sampleCount: Int, sampleTimingEntryCount: Int, sampleTimingArray: UnsafePointer<CMSampleTimingInfo>?, sampleSizeEntryCount: Int, sampleSizeArray: UnsafePointer<Int>?, sampleBufferOut: UnsafeMutablePointer<CMSampleBuffer?>) -> OSStatus { 0 }

public enum VLCMediaPlayerState { case stopped, opening, buffering, ended, error, playing, paused, esAdded }
public final class VLCTime: NSObject { public init(int: Int32) { super.init() }; public var intValue: Int32 { 0 }; public var stringValue: String { "" } }
public final class VLCMedia: NSObject { public init(url: URL) { super.init() }; public var length: VLCTime { nothing() }; public func addOption(_ o: String) {} }
public final class VLCMediaPlayer: NSObject { public override init() { super.init() }; public var drawable: Any?; public var state: VLCMediaPlayerState { .stopped }; public var isPlaying: Bool { false }; public var hasVideoOut: Bool { false }; public var videoSize: CGSize { .zero }; public var media: VLCMedia?; public var time: VLCTime!; public var rate: Float = 1; public var scaleFactor: Float = 0; public var currentAudioTrackIndex: Int32 = 0; public var currentVideoSubTitleIndex: Int32 = 0; public var audioTrackNames: [Any]!; public var audioTrackIndexes: [Any]!; public var videoSubTitlesNames: [Any]!; public var videoSubTitlesIndexes: [Any]!; public func play() {}; public func pause() {}; public func stop() {} }

// MARK: - What was missing

public struct ScrollTransitionConfiguration { public static let interactive = ScrollTransitionConfiguration(), animated = ScrollTransitionConfiguration(), identity = ScrollTransitionConfiguration() }
public enum ScrollTransitionPhase { case topLeading, identity, bottomTrailing; public var value: Double { 0 }; public var isIdentity: Bool { true } }
public protocol VisualEffect {}; public struct EmptyVisualEffect: VisualEffect {}
extension VisualEffect { public func opacity(_ o: Double) -> some VisualEffect { self }; public func scaleEffect(_ s: CGFloat, anchor: UnitPoint = .center) -> some VisualEffect { self }; public func offset(x: CGFloat = 0, y: CGFloat = 0) -> some VisualEffect { self }; public func blur(radius: CGFloat, opaque: Bool = false) -> some VisualEffect { self }; public func brightness(_ a: Double) -> some VisualEffect { self }; public func rotationEffect(_ a: Angle, anchor: UnitPoint = .center) -> some VisualEffect { self } }
extension Text { public init<F: FormatStyle>(_ i: F.FormatInput, format: F) where F.FormatInput: Equatable, F.FormatOutput == String {} }
extension ProcessInfo { public var isLowPowerModeEnabled: Bool { false }; public enum ThermalState: Int { case nominal, fair, serious, critical }; public var thermalState: ThermalState { .nominal } }
public final class NSHashTable<T: AnyObject> { public static func weakObjects() -> NSHashTable<T> { nothing() }; public init() {}; public func add(_ o: T?) {}; public func remove(_ o: T?) {}; public func contains(_ o: T?) -> Bool { false }; public var allObjects: [T] { [] }; public var count: Int { 0 } }
extension URLSessionConfiguration { public static func standInBackground(withIdentifier i: String) -> URLSessionConfiguration { nothing() }; public var sessionSendsLaunchEvents: Bool { get { false } set {} } }
public let NSURLSessionDownloadTaskResumeData = ""
extension URLResourceKey { public static let volumeAvailableCapacityForImportantUsageKey = URLResourceKey(rawValue: "") }
extension URLResourceValues { public var volumeAvailableCapacityForImportantUsage: Int64? { nil } }
extension URL { public func startAccessingSecurityScopedResource() -> Bool { true }; public func stopAccessingSecurityScopedResource() {} }
public final class NSKeyValueObservation { public func invalidate() {} }
public struct NSKeyValueObservingOptions: OptionSet { public let rawValue: UInt; public init(rawValue: UInt) { self.rawValue = rawValue }; public static let initial = NSKeyValueObservingOptions(rawValue: 1), new = NSKeyValueObservingOptions(rawValue: 2), old = NSKeyValueObservingOptions(rawValue: 4) }
public struct NSKeyValueObservedChange<V> { public let newValue: V?; public let oldValue: V? }
public protocol Observed {}
extension NSObject: Observed {}
extension Observed where Self: NSObject { public func observe<V>(_ k: KeyPath<Self, V>, options: NSKeyValueObservingOptions = [], changeHandler: @escaping (Self, NSKeyValueObservedChange<V>) -> Void) -> NSKeyValueObservation { nothing() } }
public typealias vImagePixelCount = UInt; public typealias vImage_Flags = UInt32; public typealias vImage_Error = Int
public let kvImageNoFlags = 0, kvImageEdgeExtend = 8, kvImageNoError: vImage_Error = 0
public struct vImage_Buffer { public init(data: UnsafeMutableRawPointer!, height: vImagePixelCount, width: vImagePixelCount, rowBytes: Int) {} }
public func vImageConvolve_ARGB8888(_ a: UnsafePointer<vImage_Buffer>, _ b: UnsafePointer<vImage_Buffer>, _ t: UnsafeMutableRawPointer?, _ x: vImagePixelCount, _ y: vImagePixelCount, _ k: UnsafePointer<Int16>?, _ h: UInt32, _ w: UInt32, _ d: Int32, _ bg: UnsafePointer<UInt8>?, _ f: vImage_Flags) -> vImage_Error { 0 }
public func vImageMatrixMultiply_ARGB8888(_ a: UnsafePointer<vImage_Buffer>, _ b: UnsafePointer<vImage_Buffer>, _ m: UnsafePointer<Int16>, _ d: Int32, _ p: UnsafePointer<Int16>?, _ q: UnsafePointer<Int32>?, _ f: vImage_Flags) -> vImage_Error { 0 }
public func vImageTableLookUp_ARGB8888(_ a: UnsafePointer<vImage_Buffer>, _ b: UnsafePointer<vImage_Buffer>, _ t1: UnsafePointer<UInt8>?, _ t2: UnsafePointer<UInt8>?, _ t3: UnsafePointer<UInt8>?, _ t4: UnsafePointer<UInt8>?, _ f: vImage_Flags) -> vImage_Error { 0 }

public let kCVPixelFormatType_422YpCbCr8BiPlanarVideoRange: OSType = 0, kCVPixelFormatType_422YpCbCr8BiPlanarFullRange: OSType = 0, kCVPixelFormatType_422YpCbCr10BiPlanarVideoRange: OSType = 0, kCVPixelFormatType_422YpCbCr10BiPlanarFullRange: OSType = 0
extension URLCache { public convenience init(memoryCapacity m: Int, diskCapacity d: Int) { self.init(memoryCapacity: m, diskCapacity: d, diskPath: nil) } }
extension Scene { public func onChange<V: Equatable>(of v: V, perform f: @escaping (V) -> Void) -> some Scene { self }; public func onChange<V: Equatable>(of v: V, initial: Bool = false, _ f: @escaping (V, V) -> Void) -> some Scene { self } }
public protocol Transferable {}; extension String: Transferable {}
public struct PasteButton: Plain { public init<T: Transferable>(payloadType: T.Type, onPaste: @escaping @Sendable ([T]) -> Void) {} }

public struct List<C: View>: Plain { public init(@ViewBuilder content: () -> C) {} }
public protocol DynamicViewContent: View {}
extension ForEach: DynamicViewContent {}
extension DynamicViewContent { public func onMove(perform f: ((IndexSet, Int) -> Void)?) -> some DynamicViewContent { Moved() }; public func onDelete(perform f: ((IndexSet) -> Void)?) -> some DynamicViewContent { Moved() } }
public struct Moved: Plain, DynamicViewContent {}
extension MutableCollection { public mutating func move(fromOffsets s: IndexSet, toOffset d: Int) {} }
public protocol ListStyle {}; public struct PlainListStyle: ListStyle {}; extension ListStyle where Self == PlainListStyle { public static var plain: PlainListStyle { PlainListStyle() } }
public enum EditMode { case inactive, transient, active }
extension EnvironmentValues { public var editMode: Binding<EditMode>? { get { nil } set {} } }
extension View { public func listStyle<S: ListStyle>(_ s: S) -> some View { self }; public func listRowInsets(_ e: EdgeInsets?) -> some View { self }; public func listRowBackground<V: View>(_ v: V?) -> some View { self }; public func listRowSeparatorTint(_ c: Color?) -> some View { self } }

extension URLRequest.NetworkServiceType { public static var responsiveData: Self { .default } }

open class BGTask: NSObject { public var identifier: String { "" }; public var expirationHandler: (() -> Void)?; public func setTaskCompleted(success: Bool) {} }
public final class BGContinuedProcessingTask: BGTask { public var title: String { "" }; public var subtitle: String { "" }; public var progress: Progress { nothing() }; public func updateTitle(_ t: String, subtitle: String) {} }
open class BGTaskRequest: NSObject { public var identifier: String { "" } }
public final class BGContinuedProcessingTaskRequest: BGTaskRequest { public enum SubmissionStrategy { case fail, queue }; public init(identifier: String, title: String, subtitle: String) {}; public var strategy = SubmissionStrategy.queue }
public final class BGTaskScheduler: @unchecked Sendable { public static var shared: BGTaskScheduler { nothing() }; public func register(forTaskWithIdentifier i: String, using q: DispatchQueue?, launchHandler: @escaping (BGTask) -> Void) -> Bool { true }; public func submit(_ r: BGTaskRequest) throws {} }
public struct TextKey: Hashable { public static let font = TextKey(), foregroundColor = TextKey(), kern = TextKey() }
extension NSString { public func size(withAttributes a: [TextKey: Any]?) -> CGSize { .zero } }

public protocol UIAppearanceContainer {}
extension UIViewController: UIAppearanceContainer {}
open class UIAlertController: UIViewController {}
extension UIView { public static func appearance(whenContainedInInstancesOf: [UIAppearanceContainer.Type]) -> UIView { UIView() } }

public struct SymbolRenderingMode { public static let palette = SymbolRenderingMode(), hierarchical = SymbolRenderingMode(), monochrome = SymbolRenderingMode() }

// MARK: AppIntents and CoreSpotlight

public struct LocalizedStringResource: ExpressibleByStringInterpolation, Sendable { public init(stringLiteral: String) {} }
public struct TypeDisplayRepresentation: ExpressibleByStringInterpolation, Sendable { public init(stringLiteral: String) {} }
public struct DisplayRepresentation: Sendable { public init(title: LocalizedStringResource, subtitle: LocalizedStringResource? = nil) {} }
public struct IntentDialog: ExpressibleByStringInterpolation, Sendable { public init(stringLiteral: String) {} }
public struct IntentDescription: ExpressibleByStringInterpolation, Sendable { public init(stringLiteral: String) {}; public init(_ s: LocalizedStringResource) {} }
public protocol AppEntity: Identifiable, Sendable { associatedtype DefaultQuery: EntityQuery; static var defaultQuery: DefaultQuery { get }; static var typeDisplayRepresentation: TypeDisplayRepresentation { get }; var displayRepresentation: DisplayRepresentation { get } }
public protocol EntityQuery: Sendable { associatedtype Entity: AppEntity; init(); func entities(for ids: [Entity.ID]) async throws -> [Entity]; func suggestedEntities() async throws -> [Entity] }
public protocol EntityStringQuery: EntityQuery { func entities(matching: String) async throws -> [Entity] }
@propertyWrapper public final class IntentParameter<Value> { public init(title: LocalizedStringResource, requestValueDialog: IntentDialog? = nil) {}; public var wrappedValue: Value { get { nothing() } set {} }; public var projectedValue: IntentParameter<Value> { self } }
public protocol IntentResult {}
public struct EmptyIntentResult: IntentResult {}
extension IntentResult where Self == EmptyIntentResult { public static func result() -> EmptyIntentResult { EmptyIntentResult() } }
public protocol ParameterSummary {}
public struct ParameterSummaryString<I: AppIntent>: ExpressibleByStringInterpolation {
    public struct StringInterpolation: StringInterpolationProtocol { public init(literalCapacity: Int, interpolationCount: Int) {}; public mutating func appendLiteral(_ s: String) {}; public mutating func appendInterpolation<V>(_ k: KeyPath<I, IntentParameter<V>>) {} }
    public init(stringLiteral: String) {}; public init(stringInterpolation: StringInterpolation) {}
}
public struct IntentParameterSummary<I: AppIntent>: ParameterSummary { public init(_ s: ParameterSummaryString<I>) {}; public init() {} }
public protocol AppIntent: Sendable { associatedtype PerformResult: IntentResult; associatedtype SummaryContent: ParameterSummary; init(); static var title: LocalizedStringResource { get }; func perform() async throws -> PerformResult; static var parameterSummary: SummaryContent { get } }
extension AppIntent { public typealias Parameter = IntentParameter; public typealias Summary = IntentParameterSummary<Self>; public static var parameterSummary: IntentParameterSummary<Self> { .init() } }
public enum AppShortcutPhraseToken { case applicationName }
public struct AppShortcutPhrase<I: AppIntent>: ExpressibleByStringInterpolation {
    public struct StringInterpolation: StringInterpolationProtocol { public init(literalCapacity: Int, interpolationCount: Int) {}; public mutating func appendLiteral(_ s: String) {}; public mutating func appendInterpolation(_ t: AppShortcutPhraseToken) {}; public mutating func appendInterpolation<V>(_ k: KeyPath<I, IntentParameter<V>>) {} }
    public init(stringLiteral: String) {}; public init(stringInterpolation: StringInterpolation) {}
}
public struct AppShortcut { public init<I: AppIntent>(intent: I, phrases: [AppShortcutPhrase<I>], shortTitle: LocalizedStringResource, systemImageName: String) {} }
@resultBuilder public enum AppShortcutsBuilder { public static func buildBlock(_ a: AppShortcut...) -> [AppShortcut] { a } }
public enum ShortcutTileColor { case red, grey }
public protocol AppShortcutsProvider { @AppShortcutsBuilder static var appShortcuts: [AppShortcut] { get }; static var shortcutTileColor: ShortcutTileColor { get } }
extension AppShortcutsProvider { public static func updateAppShortcutParameters() {} }
public struct ShortcutsLink: View { public init() {}; public var body: Never { fatalError() } }

public let CSSearchableItemActionType = "", CSSearchableItemActivityIdentifier = ""
public final class CSSearchableItemAttributeSet: NSObject { public init(contentType: UTType) {}; public var title: String?, contentDescription: String?, thumbnailData: Data? }
public final class CSSearchableItem: NSObject { public init(uniqueIdentifier: String?, domainIdentifier: String?, attributeSet: CSSearchableItemAttributeSet) {}; public var expirationDate: Date! }
public final class CSSearchableIndex: NSObject, @unchecked Sendable {
    public static func `default`() -> CSSearchableIndex { CSSearchableIndex() }
    public func deleteSearchableItems(withDomainIdentifiers: [String], completionHandler: ((Error?) -> Void)? = nil) {}
    public func deleteSearchableItems(withDomainIdentifiers: [String]) async throws {}
    public func indexSearchableItems(_ i: [CSSearchableItem]) async throws {}
}

// MARK: keys

public struct KeyEquivalent: ExpressibleByExtendedGraphemeClusterLiteral { public init(extendedGraphemeClusterLiteral c: Character) {}; public static let upArrow: KeyEquivalent = "a", downArrow: KeyEquivalent = "a", leftArrow: KeyEquivalent = "a", rightArrow: KeyEquivalent = "a", escape: KeyEquivalent = "a", space: KeyEquivalent = "a", `return`: KeyEquivalent = "a" }
public struct EventModifiers: OptionSet { public let rawValue: Int; public init(rawValue: Int) { self.rawValue = rawValue }; public static let command = EventModifiers(rawValue: 1), shift = EventModifiers(rawValue: 2) }
public struct KeyboardShortcut { public static let cancelAction = KeyboardShortcut(), defaultAction = KeyboardShortcut() }
extension View { public func keyboardShortcut(_ k: KeyEquivalent, modifiers: EventModifiers = .command) -> some View { self }; public func keyboardShortcut(_ s: KeyboardShortcut) -> some View { self }; public func onContinueUserActivity(_ t: String, perform: @escaping (NSUserActivity) -> Void) -> some View { self } }
public final class NSUserActivity: NSObject { public var userInfo: [AnyHashable: Any]? }

// StoreKit
public enum AppStore { @MainActor public static func requestReview(in s: UIWindowScene) {} }
// MetricKit
public class MXMetricPayload: NSObject {}
public class MXMetaData: NSObject { public var applicationBuildVersion: String { "" } }
public class MXCallStackTree: NSObject { public func jsonRepresentation() -> Data { Data() } }
public class MXDiagnostic: NSObject { public var metaData: MXMetaData { nothing() }; public var applicationVersion: String { "" } }
public class MXCrashDiagnostic: MXDiagnostic { public var callStackTree: MXCallStackTree { nothing() }; public var terminationReason: String? { nil }; public var exceptionType: NSNumber? { nil }; public var exceptionCode: NSNumber? { nil }; public var signal: NSNumber? { nil } }
public class MXHangDiagnostic: MXDiagnostic { public var callStackTree: MXCallStackTree { nothing() }; public var hangDuration: Measurement<UnitDuration> { nothing() } }
public class MXDiagnosticPayload: NSObject { public var crashDiagnostics: [MXCrashDiagnostic]? { nil }; public var hangDiagnostics: [MXHangDiagnostic]? { nil }; public var timeStampBegin: Date { Date() }; public var timeStampEnd: Date { Date() } }
public protocol MXMetricManagerSubscriber: NSObjectProtocol { func didReceive(_ payloads: [MXMetricPayload]); func didReceive(_ payloads: [MXDiagnosticPayload]) }
public class MXMetricManager: NSObject { public static var shared: MXMetricManager { nothing() }; public func add(_ s: any MXMetricManagerSubscriber) {} }

@preconcurrency @MainActor open class UIPress: NSObject {}
@preconcurrency @MainActor open class UITextField: UIView { public class var textDidEndEditingNotification: NSNotification.Name { nothing() } }
@preconcurrency @MainActor open class UIPressesEvent: NSObject {}
@preconcurrency @MainActor open class UIKeyCommand: NSObject { public init(input: String, modifierFlags: UIKeyModifierFlags, action: Selector) { super.init() }; public init(title: String = "", image: UIImage? = nil, action: Selector, input: String, modifierFlags: UIKeyModifierFlags = [], propertyList: Any? = nil) { super.init() }; open var wantsPriorityOverSystemBehavior = false; open var propertyList: Any? { nil }; public class var inputEscape: String { "" }; public class var inputUpArrow: String { "" }; public class var inputDownArrow: String { "" }; public class var inputLeftArrow: String { "" }; public class var inputRightArrow: String { "" } }
public struct UIKeyModifierFlags: OptionSet, Sendable { public let rawValue: Int; public init(rawValue: Int) { self.rawValue = rawValue }; public static let command = UIKeyModifierFlags(rawValue: 1), shift = UIKeyModifierFlags(rawValue: 2) }
