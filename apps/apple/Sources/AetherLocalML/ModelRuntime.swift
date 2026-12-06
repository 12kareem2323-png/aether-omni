import MLX

/// A runtime diagnostic for the host before opening a model. A successful tensor
/// calculation is independent of a particular checkpoint or lecture workload.
public enum ModelRuntime {
  public static func smokeTest() -> Float {
    (MLXArray(Float(2)) + MLXArray(Float(3))).item(Float.self)
  }
}
