import Foundation
import Darwin

/// Замер CPU/памяти процесса сервера через libproc (без внешних утилит).
enum ProcessStats {
    private static let timebase: (numer: UInt64, denom: UInt64) = {
        var info = mach_timebase_info_data_t()
        mach_timebase_info(&info)
        return (UInt64(info.numer), UInt64(max(info.denom, 1)))
    }()

    struct Sample {
        let cpuTimeNs: UInt64
        /// Физическая память как в «Мониторинге системы».
        let footprintBytes: UInt64
        let time: Date
    }

    static func sample(pid: pid_t) -> Sample? {
        var usage = rusage_info_v2()
        let ok = withUnsafeMutablePointer(to: &usage) { ptr -> Int32 in
            ptr.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(pid, RUSAGE_INFO_V2, $0) }
        }
        guard ok == 0 else { return nil }
        let ticks = usage.ri_user_time + usage.ri_system_time
        let ns = ticks &* timebase.numer / timebase.denom
        return Sample(cpuTimeNs: ns, footprintBytes: usage.ri_phys_footprint, time: Date())
    }

    /// Загрузка CPU в процентах от всей системы (0…100).
    static func cpuPercent(from a: Sample, to b: Sample) -> Double {
        let wall = b.time.timeIntervalSince(a.time)
        guard wall > 0, b.cpuTimeNs >= a.cpuTimeNs else { return 0 }
        let cpu = Double(b.cpuTimeNs - a.cpuTimeNs) / 1e9
        let cores = Double(ProcessInfo.processInfo.activeProcessorCount)
        return min(100, max(0, cpu / wall / cores * 100))
    }

    static var physicalMemoryMB: Int {
        Int(ProcessInfo.processInfo.physicalMemory / 1024 / 1024)
    }
}
