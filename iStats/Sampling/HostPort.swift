import Darwin

/// The host port used by the CPU and memory samplers.
///
/// Every `mach_host_self()` call adds a reference that must be released, so the port is fetched once.
enum HostPort {
    static let shared: mach_port_t = mach_host_self()
}
