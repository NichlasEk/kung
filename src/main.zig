const std = @import("std");

const Allocator = std.mem.Allocator;

const reset = "\x1b[0m";
const blue = "\x1b[38;5;33m";
const royal_blue = "\x1b[38;5;21m";
const yellow = "\x1b[38;5;226m";
const gold = "\x1b[38;5;220m";
const orange = "\x1b[38;5;208m";
const dim = "\x1b[2m";

const art_width = 38;
const art = [_][]const u8{
    blue ++ "           /\\        /\\",
    blue ++ "      ____/  \\______/_ \\____",
    royal_blue ++ "      \\  " ++ yellow ++ "TRE KRONOR" ++ royal_blue ++ "  " ++ gold ++ ".-\"\"-." ++ royal_blue ++ " /",
    royal_blue ++ "       \\__________" ++ orange ++ "/  " ++ yellow ++ "oo" ++ orange ++ "  \\" ++ royal_blue ++ "_/",
    blue ++ "           " ++ yellow ++ "||" ++ blue ++ "      " ++ orange ++ "\\_<>_/",
    blue ++ "        ___" ++ yellow ++ "||" ++ blue ++ "___  " ++ gold ++ "/\\_/\\",
    blue ++ "       /___" ++ yellow ++ "||" ++ blue ++ "___\\" ++ gold ++ "/_/ \\_\\",
    gold ++ "          " ++ yellow ++ "K U N G" ++ reset,
    dim ++ "     royal machine inspection" ++ reset,
};

const Info = struct {
    user: []const u8,
    os: []const u8,
    host: []const u8,
    kernel: []const u8,
    packages: []const u8,
    de: []const u8,
    wm: []const u8,
    terminal: []const u8,
    cpu: []const u8,
    gpu: []const u8,
    display: []const u8,
    ram: []const u8,
    uptime: []const u8,
    load: []const u8,
    processes: []const u8,
    shell: []const u8,
};

pub fn main(init: std.process.Init) !void {
    const allocator = init.arena.allocator();
    const info = Info{
        .user = try readUser(allocator, init.environ_map),
        .os = try readOsName(allocator),
        .host = try readHost(allocator),
        .kernel = try readTrimmedFile(allocator, "/proc/sys/kernel/osrelease", 256),
        .packages = try readPackages(allocator, init.environ_map),
        .de = try readDesktop(allocator, init.environ_map),
        .wm = try readWindowManager(allocator, init.environ_map),
        .terminal = try readTerminal(allocator, init.environ_map),
        .cpu = try readCpuModel(allocator),
        .gpu = try readGpu(allocator),
        .display = try readDisplay(allocator),
        .ram = try readRam(allocator),
        .uptime = try readUptime(allocator),
        .load = try readLoad(allocator),
        .processes = try readProcesses(allocator),
        .shell = try readShell(allocator, init.environ_map),
    };

    const output = try render(allocator, info);
    try writeAllStdout(output);
}

fn render(allocator: Allocator, info: Info) ![]const u8 {
    var out = std.Io.Writer.Allocating.init(allocator);
    defer out.deinit();

    const rows = [_][]const u8{
        try infoLine(allocator, "KUNG", info.user),
        try infoLine(allocator, "OS", info.os),
        try infoLine(allocator, "Host", info.host),
        try infoLine(allocator, "Kernel", info.kernel),
        try infoLine(allocator, "Pkgs", info.packages),
        try infoLine(allocator, "DE", info.de),
        try infoLine(allocator, "WM", info.wm),
        try infoLine(allocator, "Term", info.terminal),
        try infoLine(allocator, "CPU", info.cpu),
        try infoLine(allocator, "GPU", info.gpu),
        try infoLine(allocator, "Display", info.display),
        try infoLine(allocator, "RAM", info.ram),
        try infoLine(allocator, "Uptime", info.uptime),
        try infoLine(allocator, "Load", info.load),
        try infoLine(allocator, "Proc", info.processes),
        try infoLine(allocator, "Shell", info.shell),
        try infoLine(allocator, "Drift", gold ++ "stable" ++ reset),
    };

    const row_count = @max(art.len, rows.len);
    for (0..row_count) |i| {
        const left = if (i < art.len) art[i] else "";
        const right = if (i < rows.len) rows[i] else "";

        try out.writer.print("{s}", .{left});
        try writeSpaces(&out.writer, art_width - visibleLen(left));
        try out.writer.print("  {s}\n", .{right});
    }

    return out.toOwnedSlice();
}

fn infoLine(allocator: Allocator, label: []const u8, value: []const u8) ![]const u8 {
    return std.fmt.allocPrint(allocator, yellow ++ "{s:<8}" ++ reset ++ "{s}", .{ label, value });
}

fn writeSpaces(writer: *std.Io.Writer, count: usize) !void {
    for (0..count) |_| {
        try writer.writeByte(' ');
    }
}

fn visibleLen(text: []const u8) usize {
    var len: usize = 0;
    var i: usize = 0;
    while (i < text.len) {
        if (text[i] == 0x1b and i + 1 < text.len and text[i + 1] == '[') {
            i += 2;
            while (i < text.len and text[i] != 'm') : (i += 1) {}
            if (i < text.len) i += 1;
            continue;
        }

        len += 1;
        i += 1;
    }

    return len;
}

fn readTrimmedFile(allocator: Allocator, path: []const u8, max_bytes: usize) ![]const u8 {
    const data = readFile(allocator, path, max_bytes) catch return "unknown";
    const trimmed = std.mem.trim(u8, data, " \t\r\n");
    if (trimmed.len == 0) return "unknown";

    // Keep returned slices stable after trimming by making a right-sized copy.
    return allocator.dupe(u8, trimmed) catch "unknown";
}

fn readFile(allocator: Allocator, path: []const u8, max_bytes: usize) ![]u8 {
    const fd = std.posix.openat(std.posix.AT.FDCWD, path, .{ .CLOEXEC = true }, 0) catch return error.ReadFailed;
    defer _ = std.os.linux.close(fd);

    const data = allocator.alloc(u8, max_bytes) catch return error.ReadFailed;

    var offset: usize = 0;
    while (offset < max_bytes) {
        const n = std.posix.read(fd, data[offset..]) catch return error.ReadFailed;
        if (n == 0) break;
        offset += n;
    }

    return data[0..offset];
}

fn writeAllStdout(data: []const u8) !void {
    var written: usize = 0;
    while (written < data.len) {
        const rc = std.os.linux.write(std.posix.STDOUT_FILENO, data[written..].ptr, data.len - written);
        switch (std.os.linux.errno(rc)) {
            .SUCCESS => written += rc,
            .INTR => continue,
            else => return error.WriteFailed,
        }
    }
}

fn countDirEntries(path: []const u8, mode: enum { all, numeric }) u32 {
    const fd = std.posix.openat(std.posix.AT.FDCWD, path, .{ .CLOEXEC = true, .DIRECTORY = true }, 0) catch return 0;
    defer _ = std.os.linux.close(fd);

    var total: u32 = 0;
    var buf: [8192]u8 align(@alignOf(usize)) = undefined;
    while (true) {
        const rc = std.os.linux.getdents64(fd, &buf, buf.len);
        switch (std.os.linux.errno(rc)) {
            .SUCCESS => {},
            .INTR => continue,
            else => return total,
        }
        if (rc == 0) break;

        var offset: usize = 0;
        while (offset < rc) {
            const reclen = std.mem.readInt(u16, buf[offset + 16 ..][0..2], .little);
            const dtype = buf[offset + 18];
            const name = std.mem.sliceTo(buf[offset + 19 .. rc], 0);

            if (!isDotEntry(name)) {
                if (mode == .all and (dtype == 4 or dtype == 0)) {
                    total += 1;
                } else if (mode == .numeric and isAllDigits(name)) {
                    total += 1;
                }
            }

            if (reclen == 0) break;
            offset += reclen;
        }
    }

    return total;
}

fn firstDirEntry(allocator: Allocator, path: []const u8) []const u8 {
    const fd = std.posix.openat(std.posix.AT.FDCWD, path, .{ .CLOEXEC = true, .DIRECTORY = true }, 0) catch return "unknown";
    defer _ = std.os.linux.close(fd);

    var buf: [4096]u8 align(@alignOf(usize)) = undefined;
    while (true) {
        const rc = std.os.linux.getdents64(fd, &buf, buf.len);
        switch (std.os.linux.errno(rc)) {
            .SUCCESS => {},
            .INTR => continue,
            else => return "unknown",
        }
        if (rc == 0) return "unknown";

        var offset: usize = 0;
        while (offset < rc) {
            const reclen = std.mem.readInt(u16, buf[offset + 16 ..][0..2], .little);
            const dtype = buf[offset + 18];
            const name = std.mem.sliceTo(buf[offset + 19 .. rc], 0);

            if (!isDotEntry(name) and (dtype == 4 or dtype == 0)) {
                return allocator.dupe(u8, name) catch "unknown";
            }

            if (reclen == 0) break;
            offset += reclen;
        }
    }
}

fn isDotEntry(name: []const u8) bool {
    return std.mem.eql(u8, name, ".") or std.mem.eql(u8, name, "..");
}

fn isAllDigits(name: []const u8) bool {
    if (name.len == 0) return false;
    for (name) |c| {
        if (c < '0' or c > '9') return false;
    }
    return true;
}

fn readUser(allocator: Allocator, environ_map: *std.process.Environ.Map) ![]const u8 {
    const user = environ_map.get("USER") orelse environ_map.get("LOGNAME") orelse "unknown";
    const host = try readTrimmedFile(allocator, "/proc/sys/kernel/hostname", 256);
    if (std.mem.eql(u8, user, "unknown") and std.mem.eql(u8, host, "unknown")) return "unknown";
    return std.fmt.allocPrint(allocator, "{s}@{s}", .{ user, host }) catch "unknown";
}

fn readOsName(allocator: Allocator) ![]const u8 {
    const data = readFile(allocator, "/etc/os-release", 16 * 1024) catch return "unknown";

    var lines = std.mem.splitScalar(u8, data, '\n');
    while (lines.next()) |line| {
        if (!std.mem.startsWith(u8, line, "PRETTY_NAME=")) continue;

        const raw = std.mem.trim(u8, line["PRETTY_NAME=".len..], " \t\r\n");
        const value = unquote(raw);
        if (value.len == 0) return "unknown";
        return withMachineArch(allocator, value);
    }

    return "unknown";
}

fn withMachineArch(allocator: Allocator, name: []const u8) []const u8 {
    const machine = std.posix.uname().machine;
    const arch = std.mem.sliceTo(&machine, 0);
    if (arch.len == 0) return allocator.dupe(u8, name) catch "unknown";

    return std.fmt.allocPrint(allocator, "{s} {s}", .{ name, arch }) catch "unknown";
}

fn readHost(allocator: Allocator) ![]const u8 {
    const product = try readTrimmedFile(allocator, "/sys/devices/virtual/dmi/id/product_name", 256);
    if (!std.mem.eql(u8, product, "unknown")) return product;

    return readTrimmedFile(allocator, "/proc/sys/kernel/hostname", 256);
}

fn readPackages(allocator: Allocator, environ_map: *std.process.Environ.Map) ![]const u8 {
    const pacman = countDirEntries("/var/lib/pacman/local", .all);
    const flatpak_system = countDirEntries("/var/lib/flatpak/app", .all);
    var flatpak_user: u32 = 0;

    if (environ_map.get("HOME")) |home| {
        const user_flatpak_path = std.fmt.allocPrint(allocator, "{s}/.local/share/flatpak/app", .{home}) catch "";
        if (user_flatpak_path.len > 0) flatpak_user = countDirEntries(user_flatpak_path, .all);
    }

    const flatpak = flatpak_system + flatpak_user;
    if (pacman == 0 and flatpak == 0) return "unknown";
    if (pacman > 0 and flatpak > 0) {
        return std.fmt.allocPrint(allocator, "{} pacman, {} flatpak", .{ pacman, flatpak }) catch "unknown";
    }
    if (pacman > 0) return std.fmt.allocPrint(allocator, "{} pacman", .{pacman}) catch "unknown";
    return std.fmt.allocPrint(allocator, "{} flatpak", .{flatpak}) catch "unknown";
}

fn readDesktop(allocator: Allocator, environ_map: *std.process.Environ.Map) ![]const u8 {
    const value = environ_map.get("XDG_CURRENT_DESKTOP") orelse
        environ_map.get("XDG_SESSION_DESKTOP") orelse
        environ_map.get("DESKTOP_SESSION") orelse
        "unknown";
    return allocator.dupe(u8, value) catch "unknown";
}

fn readWindowManager(allocator: Allocator, environ_map: *std.process.Environ.Map) ![]const u8 {
    const session_type = environ_map.get("XDG_SESSION_TYPE") orelse "unknown";

    if (environ_map.get("HYPRLAND_INSTANCE_SIGNATURE") != null) {
        return std.fmt.allocPrint(allocator, "Hyprland ({s})", .{session_type}) catch "Hyprland";
    }
    if (environ_map.get("SWAYSOCK") != null) {
        return std.fmt.allocPrint(allocator, "sway ({s})", .{session_type}) catch "sway";
    }
    if (!std.mem.eql(u8, session_type, "unknown")) {
        return allocator.dupe(u8, session_type) catch "unknown";
    }

    return "unknown";
}

fn readTerminal(allocator: Allocator, environ_map: *std.process.Environ.Map) ![]const u8 {
    if (environ_map.get("KITTY_PID") != null) return "kitty";
    if (environ_map.get("ALACRITTY_SOCKET") != null) return "alacritty";
    if (environ_map.get("TERM_PROGRAM")) |program| return allocator.dupe(u8, program) catch "unknown";
    if (environ_map.get("TERM")) |term| return allocator.dupe(u8, term) catch "unknown";
    return "unknown";
}

fn readCpuModel(allocator: Allocator) ![]const u8 {
    const data = readFile(allocator, "/proc/cpuinfo", 1024 * 1024) catch return "unknown";

    var model: ?[]const u8 = null;
    var cores: u32 = 0;

    var lines = std.mem.splitScalar(u8, data, '\n');
    while (lines.next()) |line| {
        if (std.mem.startsWith(u8, line, "model name")) {
            if (model != null) continue;
            const colon = std.mem.indexOfScalar(u8, line, ':') orelse continue;
            const value = std.mem.trim(u8, line[colon + 1 ..], " \t\r\n");
            if (value.len != 0) model = value;
        } else if (std.mem.startsWith(u8, line, "processor")) {
            cores += 1;
        }
    }

    const cpu = model orelse return "unknown";
    const short = shortCpuName(allocator, cpu);
    if (cores > 0) {
        return std.fmt.allocPrint(allocator, "{s} ({})", .{ short, cores }) catch "unknown";
    }

    return allocator.dupe(u8, short) catch "unknown";
}

fn shortCpuName(allocator: Allocator, cpu: []const u8) []const u8 {
    var value = cpu;

    if (std.mem.indexOf(u8, value, " @ ")) |at| {
        value = value[0..at];
    }

    if (std.mem.startsWith(u8, value, "Intel(R) Xeon(R) CPU ")) {
        return std.fmt.allocPrint(allocator, "Intel Xeon {s}", .{value["Intel(R) Xeon(R) CPU ".len..]}) catch value;
    }
    if (std.mem.startsWith(u8, value, "Intel(R) Core(TM) ")) {
        return std.fmt.allocPrint(allocator, "Intel Core {s}", .{value["Intel(R) Core(TM) ".len..]}) catch value;
    }
    if (std.mem.startsWith(u8, value, "AMD Ryzen ")) {
        return std.fmt.allocPrint(allocator, "Ryzen {s}", .{value["AMD Ryzen ".len..]}) catch value;
    }

    return value;
}

fn readGpu(allocator: Allocator) ![]const u8 {
    const gpu_id = firstDirEntry(allocator, "/proc/driver/nvidia/gpus");
    if (!std.mem.eql(u8, gpu_id, "unknown")) {
        const path = std.fmt.allocPrint(allocator, "/proc/driver/nvidia/gpus/{s}/information", .{gpu_id}) catch return "unknown";
        const data = readFile(allocator, path, 4096) catch return "unknown";
        var lines = std.mem.splitScalar(u8, data, '\n');
        while (lines.next()) |line| {
            if (!std.mem.startsWith(u8, line, "Model:")) continue;
            const value = std.mem.trim(u8, line["Model:".len..], " \t\r\n");
            if (value.len == 0) return "unknown";
            return allocator.dupe(u8, value) catch "unknown";
        }
    }

    return "unknown";
}

fn readDisplay(allocator: Allocator) ![]const u8 {
    const raw = try readTrimmedFile(allocator, "/sys/class/graphics/fb0/virtual_size", 64);
    if (std.mem.eql(u8, raw, "unknown")) return "unknown";

    const comma = std.mem.indexOfScalar(u8, raw, ',') orelse return raw;
    return std.fmt.allocPrint(allocator, "{s}x{s}", .{ raw[0..comma], raw[comma + 1 ..] }) catch raw;
}

fn readRam(allocator: Allocator) ![]const u8 {
    const data = readFile(allocator, "/proc/meminfo", 16 * 1024) catch return "unknown";

    var total_kib: ?u64 = null;
    var available_kib: ?u64 = null;

    var lines = std.mem.splitScalar(u8, data, '\n');
    while (lines.next()) |line| {
        if (std.mem.startsWith(u8, line, "MemTotal:")) {
            total_kib = parseMeminfoValue(line);
        } else if (std.mem.startsWith(u8, line, "MemAvailable:")) {
            available_kib = parseMeminfoValue(line);
        }
    }

    const total = total_kib orelse return "unknown";
    const available = available_kib orelse return "unknown";
    const used = if (total > available) total - available else 0;

    return std.fmt.allocPrint(allocator, "{} MiB / {} MiB", .{
        used / 1024,
        total / 1024,
    }) catch "unknown";
}

fn parseMeminfoValue(line: []const u8) ?u64 {
    const colon = std.mem.indexOfScalar(u8, line, ':') orelse return null;
    var parts = std.mem.tokenizeAny(u8, line[colon + 1 ..], " \t");
    const number = parts.next() orelse return null;
    return std.fmt.parseInt(u64, number, 10) catch null;
}

fn readUptime(allocator: Allocator) ![]const u8 {
    const data = readFile(allocator, "/proc/uptime", 256) catch return "unknown";
    var parts = std.mem.tokenizeAny(u8, data, " \t\r\n");
    const seconds_text = parts.next() orelse return "unknown";

    const dot = std.mem.indexOfScalar(u8, seconds_text, '.') orelse seconds_text.len;
    const seconds = std.fmt.parseInt(u64, seconds_text[0..dot], 10) catch return "unknown";
    const hours = seconds / 3600;
    const minutes = (seconds % 3600) / 60;

    return std.fmt.allocPrint(allocator, "{}h {}m", .{ hours, minutes }) catch "unknown";
}

fn readLoad(allocator: Allocator) ![]const u8 {
    const data = readFile(allocator, "/proc/loadavg", 256) catch return "unknown";
    var parts = std.mem.tokenizeAny(u8, data, " \t\r\n");
    const one = parts.next() orelse return "unknown";
    const five = parts.next() orelse return "unknown";
    const fifteen = parts.next() orelse return "unknown";
    return std.fmt.allocPrint(allocator, "{s}, {s}, {s}", .{ one, five, fifteen }) catch "unknown";
}

fn readProcesses(allocator: Allocator) ![]const u8 {
    const processes = countDirEntries("/proc", .numeric);
    if (processes == 0) return "unknown";
    return std.fmt.allocPrint(allocator, "{}", .{processes}) catch "unknown";
}

fn readShell(allocator: Allocator, environ_map: *std.process.Environ.Map) ![]const u8 {
    const shell = environ_map.get("SHELL") orelse return "unknown";
    const base = std.fs.path.basename(shell);
    if (base.len == 0) return "unknown";

    const version = readShellVersion(allocator, base);
    if (std.mem.eql(u8, version, "unknown")) {
        return allocator.dupe(u8, base) catch "unknown";
    }

    return std.fmt.allocPrint(allocator, "{s} {s}", .{ base, version }) catch "unknown";
}

fn readShellVersion(allocator: Allocator, shell: []const u8) []const u8 {
    if (std.mem.eql(u8, shell, "zsh")) {
        return readFirstEnvValue(allocator, "/proc/self/environ", "ZSH_VERSION=");
    }

    if (std.mem.eql(u8, shell, "bash")) {
        return readFirstEnvValue(allocator, "/proc/self/environ", "BASH_VERSION=");
    }

    return "unknown";
}

fn readFirstEnvValue(allocator: Allocator, path: []const u8, key: []const u8) []const u8 {
    const data = readFile(allocator, path, 64 * 1024) catch return "unknown";
    var entries = std.mem.splitScalar(u8, data, 0);
    while (entries.next()) |entry| {
        if (!std.mem.startsWith(u8, entry, key)) continue;
        const value = entry[key.len..];
        if (value.len == 0) return "unknown";
        return allocator.dupe(u8, value) catch "unknown";
    }

    return "unknown";
}

fn unquote(value: []const u8) []const u8 {
    if (value.len >= 2 and value[0] == '"' and value[value.len - 1] == '"') {
        return value[1 .. value.len - 1];
    }

    return value;
}
