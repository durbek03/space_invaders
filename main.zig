const std = @import("std");
const List = @import("List.zig");
const Io = std.Io;
const print = std.debug.print;

const TOP = [_]u8{ 27, 91, 65 };
const BOTTOM = [_]u8{ 27, 91, 66 };
const RIGHT = [_]u8{ 27, 91, 67 };
const LEFT = [_]u8{ 27, 91, 68 };
const SPACE = [_]u8{ 32, 91, 68 };

pub fn main(init: std.process.Init) !void {
    const stdin = Io.File.stdin();
    const stdout = Io.File.stdout();
    _ = try stdout.writeStreamingAll(init.io, "\x1B[?25l\x1B[2J");
    
    try buffer_off(&stdin);
    const termSize = try GetScreenSize(stdout);
    //make sure it is even because two lines here in this array equals to 1 line in terminal. we cant draw a half a line
    const shortSideLines = if (termSize.height < termSize.width) termSize.height-1 else termSize.width;
    const shortSide = shortSideLines * 2;

    var array: [10000]u2 = [_]u2{1} ** 10000;
    const list = List.init(u2);
    const slice = array[0..shortSide*shortSide];
    var managedList = try list.fromArray(slice, shortSide, shortSide);
    var canvas = Canvas() {
        .grid = managedList,
    };

    const returnType = @typeInfo(@TypeOf(Io.File.readStreaming)).@"fn".return_type.?;
    var inputArray: [3]u8 = undefined;
    const inputSlice = [_][]u8{&inputArray};
    const Result = union(enum) {
        work: returnType
    };
    var buf: [1]Result = undefined;
    var select = Io.Select(Result).init(init.io, &buf);
    var isPending = false;

    const COL = 6;
    const ROW = 4;
    //pad between
    const PAD = 3;
    const PAD_VERT = 5;
    const alienWidth = bit_masked_alien[0].len;
    const singleLinePadLen = (COL - 1) * PAD;
    const singleLineLen = alienWidth * COL + singleLinePadLen;
    const startX = (shortSide - singleLineLen) / 2; 
    const startY = shortSide - 10;

    const objSize = @sizeOf(?Object);
    //for appending null and swapping from mid arraylist
    //refer to swapRemove method used;
    const alienBufSize = (COL*ROW+1)*objSize;
    const bulletBufSize = 10*objSize;
    var buffer: [alienBufSize+bulletBufSize]u8 = undefined;

    var fba = std.heap.FixedBufferAllocator.init(&buffer);
    const bulletArray = try std.ArrayList(Object).initCapacity(fba.allocator(), 10);
    const alienArray = try std.ArrayList(?Object).initCapacity(fba.allocator(), COL*ROW+1);

    var gameState = GameState {
        .aliens = alienArray,
        .ship = Object{
            .x = 0,
            .y = 0,
        },
        .bullets = bulletArray
    };

    var currentIndex: usize = 0;
    for (0..4) |i| {
        const y = startY - (i+1)*PAD_VERT;
        for (0..6) |j| {
            const x = startX + (alienWidth-1)*j + j*PAD;
            const alien = Object {
                .x = @intCast(x),
                .y = @intCast(y)
            };
            try gameState.aliens.append(fba.allocator(), alien);
            currentIndex = currentIndex + 1;
        }
    }

    var lastBulletTime: ?Io.Timestamp = null;

    while (true) {
        for (slice) |*bit| {
            bit.* = 0;
        }
        if (isPending) {
            var inBuf: [1]Result = undefined;
            const copied = try select.awaitMany(&inBuf, 0);

            if (copied > 0) {
                if (std.mem.eql(u8, &inputArray, &TOP)) {
                    // print("TOP\n", .{});
                } else if (std.mem.eql(u8, &inputArray, &BOTTOM)) {
                    // print("BOTTOM\n", .{});
                } else if (std.mem.eql(u8, &inputArray, &RIGHT)) {
                    const shipWidth = bit_masked_ship[0].len;
                    const lastIndex = shortSide - 1;
                    const rightSideIndex = gameState.ship.x + shipWidth-1;
                    // print("qwe {}, {}, {}\n", .{gameState.ship.x, shipWidth, lastIndex});
                    if (rightSideIndex < lastIndex) {
                        gameState.ship.x = gameState.ship.x + 1;
                    }
                } else if (std.mem.eql(u8, &inputArray, &LEFT)) {
                    if (gameState.ship.x > 0) {
                        gameState.ship.x = gameState.ship.x - 1;
                    } 
                } else if (std.mem.eql(u8, &inputArray, &SPACE)) {
                    print("SPACE\n", .{});
                }
                isPending = false;
            }
        } else {
            select.async(.work, Io.File.readStreaming, .{stdin, init.io, &inputSlice});
            isPending = true;
        }

        canvas.put(gameState.ship.x, gameState.ship.y, bit_masked_ship);
        for (gameState.aliens.items, 0..) |alien, index| {
            if (alien) |a| {
                for (gameState.bullets.items) |bullet| {
                    const collided = bullet.y >= a.y and bullet.y < a.y + bit_masked_alien.len and bullet.x >= a.x and bullet.x < a.x + bit_masked_alien[0].len;
                    if (collided) {
                        _ = gameState.bullets.pop();
                        _ = try gameState.aliens.append(fba.allocator(), null);
                        _ = gameState.aliens.swapRemove(index);
                        break;
                    }
                }
                canvas.put(a.x, a.y, bit_masked_alien);
            }
        }

        for (gameState.bullets.items) |*bullet| {
            if (bullet.y+bit_masked_bullet.len < shortSide) {
                bullet.y = bullet.y + 1;
                canvas.put(bullet.x, bullet.y, bit_masked_bullet);
            } else {
                _ = gameState.bullets.pop();
            }
        }

        if (lastBulletTime == null or lastBulletTime.?.untilNow(init.io, .awake).toSeconds() >= 1 ) {
            const bullet = Object {
                .x = gameState.ship.x+1,
                .y = gameState.ship.y+1,
            };
            try gameState.bullets.insert(fba.allocator(), 0, bullet);
            canvas.put(bullet.x, bullet.y, bit_masked_bullet);
            lastBulletTime = Io.Timestamp.now(init.io, .awake);
        }

        try render(stdout, &managedList, init);
        try init.io.sleep(Io.Duration.fromMilliseconds(16), .awake);
    }

    try buffer_on(stdin);
}

fn render(stdout: Io.File, list: *List.init(u2), init: std.process.Init) !void {
    var array: [32*1000]u8 = undefined;
    var fba = std.heap.FixedBufferAllocator.init(&array);
    const allocator = fba.allocator();
    var arraylist = try std.ArrayList(u8).initCapacity(fba.allocator(), 1);

    var i: usize = 0;
    while (list.validIndex(i)) {
        if (i % 2 != 0) {
            i = i + 1;
            continue;
        }

        const row1 = list.index(i);
        const row2 = list.index(i + 1);
        for (0..row1.len) |index| {
            const bit1 = row1[index];
            const bit2 = row2[index];

            if (bit1 == 0 and bit2 == 0) {
                try arraylist.appendSlice(allocator, " ");
            } else if (bit1 == 1 and bit2 == 1) {
                try arraylist.appendSlice(allocator, "█");
            } else if (bit1 == 1 and bit2 == 0) {
                try arraylist.appendSlice(allocator, "▀");
            } else if (bit1 == 0 and bit2 == 1) {
                try arraylist.appendSlice(allocator, "▄");
            }
        }
        try arraylist.appendSlice(allocator, "\n");

        i = i + 1;
    }
    const slice = try arraylist.toOwnedSlice(allocator);
    // _ = slice;
    // _ = init;
    // _ = stdout;
    var a: [1][]u8 = .{slice}; 
    _ = try stdout.writeStreaming(init.io, "\x1b[H\x1b[2;42m", &a, 1);
}

fn Canvas() type {
    return struct {
        grid: List.init(u2),
        const Self = @This();

        fn put(self: *Self, x: u16, y: u16, array: anytype) void {
            const lastIndex = self.grid.height - 1;
            var i: usize = lastIndex - y - (array.len - 1);

            for (array) |row| {
                const gridLine = self.grid.index(i);
                for (row, 0..) |bit, index| {
                    gridLine[x+index] = bit;
                }
                i = i + 1;
            }
        }
    };
}

const Object = struct {
    x: u16,
    y: u16,
};

const GameState = struct {
    aliens: std.ArrayList(?Object),
    bullets: std.ArrayList(Object),
    ship: Object
};

const bit_masked_alien = [_][2]u2{
     .{1,1},
     .{1,1},
};

const bit_masked_bullet = [_][1]u2{
     .{1},
     .{1},
};

const bit_masked_ship = [_][3]u2{
    .{0,1,0},
    .{1,1,1},
};

fn GetScreenSize(file: Io.File) !TermSize {
    var buf: std.posix.winsize = undefined;
    return switch (std.posix.errno(
        std.posix.system.ioctl(
            file.handle,
            std.posix.T.IOCGWINSZ,
            @intFromPtr(&buf),
        ),
    )) {
        .SUCCESS => TermSize{
            .width = buf.col,
            .height = buf.row,
        },
        else => error.IoctlError,
    };
}

const TermSize = struct {
    width: u32,
    height: u32,
};

pub fn buffer_on(stdin: *const Io.File) !void {
    const term = try std.posix.tcgetattr(stdin.handle);
    try std.posix.tcsetattr(stdin.handle, .NOW, term);
}

pub fn buffer_off(stdin: *const Io.File) !void {
    var term = try std.posix.tcgetattr(stdin.handle);
    term.lflag.ICANON = false;
    term.lflag.ECHO = false;
    try std.posix.tcsetattr(stdin.handle, .NOW, term);
}

