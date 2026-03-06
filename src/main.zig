const std = @import("std");
const Io = std.Io;
const Allocator = std.mem.Allocator;
const Arena = std.heap.ArenaAllocator;

pub fn main(init: std.process.Init) !void {
    const arena: std.mem.Allocator = init.arena.allocator();
    const io = init.io;

    var stdout_buffer: [1024]u8 = undefined;
    var stdout_file_writer: Io.File.Writer = .init(.stdout(), io, &stdout_buffer);
    const stdout = &stdout_file_writer.interface;

    var collector = Collector.init(io, arena);
    defer collector.deinit();

    const os_name = try collector.getOs();
    const uptime = try collector.getUptime();

    try stdout.print("OS: {s}\n", .{os_name});
    try stdout.print("Uptime: {f}\n", .{uptime});

    try stdout.flush();
}

const Collector = struct {
    arena: Arena,
    io: Io,

    pub fn init(io: Io, arena: Allocator) Collector {
        return Collector{ .arena = Arena.init(arena), .io = io };
    }

    pub fn deinit(self: Collector) void {
        self.arena.deinit();
    }

    fn getOs(self: *Collector) ![]const u8 {
        // Open /etc/os-release.
        const os_release =
            try std.Io.Dir.openFileAbsolute(self.io, "/etc/os-release", .{});
        defer os_release.close(self.io);

        var reader_buf: [512]u8 = undefined;
        var rdr = os_release.reader(self.io, &reader_buf);

        while (true) {
            const line = try rdr.interface.takeDelimiter('\n') orelse break;
            var toks = std.mem.tokenizeAny(u8, line, "=");
            const key = toks.next().?;
            const val = toks.next().?;

            if (std.mem.eql(u8, key, "PRETTY_NAME")) {
                const val_no_quotes = std.mem.trim(u8, val, "\"");

                return self.arena.allocator().dupe(u8, val_no_quotes);
            }
        }

        return error.NameNotFound;
    }

    pub const Uptime = struct {
        days: u64,
        hours: u64,
        minutes: u64,
        seconds: u64,

        pub fn format(
            self: @This(),
            writer: *std.Io.Writer,
        ) std.Io.Writer.Error!void {
            var levels: u8 = 4;

            if (self.days > 0 and levels >= 1) {
                try writer.print("{d}d", .{self.days});
                levels -= 1;
            }

            if (self.hours > 0 and levels >= 1) {
                try writer.print("{d}h", .{self.hours});
                levels -= 1;
            }

            if (self.minutes > 0 and levels >= 1) {
                try writer.print("{d}m", .{self.minutes});
                levels -= 1;
            }

            if (levels >= 1) {
                try writer.print("{d}s", .{self.seconds});
                levels -= 1;
            }
        }
    };

    pub fn getUptime(_: *Collector) !Uptime {
        const time = std.time;
        const linux = std.os.linux;

        var sysinfo: linux.Sysinfo = undefined;
        if (linux.sysinfo(&sysinfo) != 0) return error.SysinfoFailed;

        var uptime: u64 = @intCast(sysinfo.uptime);

        const days = uptime / time.s_per_day;
        uptime -= days * time.s_per_day;

        const hours = uptime / time.s_per_hour;
        uptime -= hours * time.s_per_hour;

        const minutes = uptime / time.s_per_min;
        const seconds = uptime - minutes * time.s_per_min;

        return .{
            .days = days,
            .hours = hours,
            .minutes = minutes,
            .seconds = seconds,
        };
    }
};
