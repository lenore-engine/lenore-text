const std = @import("std");
const res = @import("lenore-resources");
const text = @import("lenore-text");

const testing = std.testing;

// A face with no outlines, only two one-bit strikes, made for these tests: at
// 8 pixels to the em and at 16. Its one glyph, mapped to "X", is a hollow
// square. At 8 it is 6 pixels a side with a ring 1 pixel wide, its left edge 1
// pixel right of the pen and its top 7 above the baseline; at 16 it is 12 a
// side with a ring of 2, 2 right of the pen and 14 up. Each row of a strike is
// a bit to a pixel, so the 6-pixel rows are one byte of coverage each.
const strikes = @embedFile("fonts/Strikes.otb");

fn squareOf(library: text.Library, pixels: u32) !struct { face: text.Face, index: u32 } {
    var face: text.Face = try .open(library, strikes, .{ .pixel_size = pixels });
    errdefer face.deinit();
    var shaper: text.Shaper = try .init(4);
    defer shaper.deinit();
    var storage: [4]res.ShapedGlyph = undefined;
    const count = try shaper.shape(face, "X", &storage);
    try testing.expectEqual(@as(usize, 1), count);
    return .{ .face = face, .index = storage[0].index };
}

// A face of strikes has no size but theirs. One between the two takes the
// nearer, and one as near to both takes the larger.
test "a face of strikes opens at the strike nearest the size asked for" {
    var library: text.Library = try .init();
    defer library.deinit();

    const cases = [_][2]u32{ .{ 8, 8 }, .{ 11, 8 }, .{ 12, 16 }, .{ 16, 16 }, .{ 40, 16 }, .{ 1, 8 } };
    for (cases) |case| {
        var face: text.Face = try .open(library, strikes, .{ .pixel_size = case[0] });
        defer face.deinit();
        try testing.expectEqual(case[1], face.pixel_size);
    }

    // A scalable face keeps the size it was asked for.
    var ahem: text.Face = try .open(library, @embedFile("fonts/Ahem.ttf"), .{ .pixel_size = 11 });
    defer ahem.deinit();
    try testing.expectEqual(@as(u32, 11), ahem.pixel_size);
}

test "a one-bit strike is coverage a bit to a pixel" {
    var library: text.Library = try .init();
    defer library.deinit();
    var square = try squareOf(library, 8);
    defer square.face.deinit();

    const coverage = try text.render(square.face, square.index, 0);
    try testing.expectEqual(@as(u32, 1), coverage.bits);
    try testing.expectEqual(@as(u32, 1), coverage.channels);
    try testing.expectEqual(@as(u32, 6), coverage.width);
    try testing.expectEqual(@as(u32, 6), coverage.rows);
    try testing.expectEqual(@as(i32, 1), coverage.left);
    try testing.expectEqual(@as(i32, 7), coverage.top);
    try testing.expectEqual(@as(u32, 1), coverage.rowBytes());

    // The ring's rows: the top and bottom full, the four between lit only at
    // their two ends, the pixels in the high six bits of each byte.
    const expected = [_]u8{ 0b111111_00, 0b100001_00, 0b100001_00, 0b100001_00, 0b100001_00, 0b111111_00 };
    for (expected, 0..) |byte, row| {
        try testing.expectEqualSlices(u8, &.{byte}, coverage.row(@intCast(row)));
    }
}

// A lit bit is a fully covered texel and an unlit one is none, in all four
// channels as a grayscale glyph's coverage is.
test "the atlas turns a one-bit strike into whole coverage" {
    var library: text.Library = try .init();
    defer library.deinit();
    var square = try squareOf(library, 16);
    defer square.face.deinit();
    var atlas: text.Atlas = try .init(testing.allocator, 64, 64);
    defer atlas.deinit(testing.allocator);

    const placed = try atlas.glyph(testing.allocator, .{ .font = 0, .glyph = square.index, .bucket = 0 }, square.face);
    try testing.expectEqual(@as(f32, 12), placed.width);

    const stride = text.atlas_channels;
    const x: u32 = @intFromFloat(placed.u_min * @as(f32, @floatFromInt(atlas.width)));
    const y: u32 = @intFromFloat(placed.v_min * @as(f32, @floatFromInt(atlas.height)));
    const texel = struct {
        fn at(a: *const text.Atlas, column: u32, row: u32) []const u8 {
            return a.pixels[(row * a.width + column) * stride ..][0..stride];
        }
    }.at;

    // The ring is two pixels wide: the second column and row are lit, the
    // third are not, and neither is the middle.
    try testing.expectEqualSlices(u8, &.{ 255, 255, 255, 255 }, texel(&atlas, x, y));
    try testing.expectEqualSlices(u8, &.{ 255, 255, 255, 255 }, texel(&atlas, x + 1, y + 6));
    try testing.expectEqualSlices(u8, &.{ 0, 0, 0, 0 }, texel(&atlas, x + 2, y + 6));
    try testing.expectEqualSlices(u8, &.{ 0, 0, 0, 0 }, texel(&atlas, x + 6, y + 6));
    try testing.expectEqualSlices(u8, &.{ 255, 255, 255, 255 }, texel(&atlas, x + 11, y + 11));
}
