import Darwin

extension MeetingClock {
    static var hostTime: UInt64 { mach_absolute_time() }

    static func startingNow() -> MeetingClock {
        var base = mach_timebase_info_data_t()
        mach_timebase_info(&base)
        return MeetingClock(
            origin: hostTime, secondsPerTick: Double(base.numer) / Double(base.denom) / 1_000_000_000
        )
    }
}
