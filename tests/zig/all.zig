//! The Zig core's tests, one file for each type (docs/testing.md). zig build test runs the files listed here, and
//! scripts/test.sh fails when one in this folder is not.
comptime {
    _ = @import("AtlasTests.zig");
    _ = @import("CheckTests.zig");
    _ = @import("ClusterTests.zig");
    _ = @import("ConfigTests.zig");
    _ = @import("FaceTests.zig");
    _ = @import("FrameTests.zig");
    _ = @import("KeymapTests.zig");
    _ = @import("MascotTests.zig");
    _ = @import("OutboxTests.zig");
    _ = @import("PreeditTests.zig");
    _ = @import("PtyTests.zig");
    _ = @import("ScreenTextTests.zig");
    _ = @import("SeenCellsTests.zig");
    _ = @import("SessionCommandTests.zig");
    _ = @import("SessionCompressionTests.zig");
    _ = @import("SessionExtendSelectionTests.zig");
    _ = @import("SessionHoldTests.zig");
    _ = @import("SessionInputTests.zig");
    _ = @import("SessionOutputResizeTests.zig");
    _ = @import("SessionOutputSoFarTests.zig");
    _ = @import("SessionOutputTests.zig");
    _ = @import("SessionPointerTests.zig");
    _ = @import("SessionProcessTests.zig");
    _ = @import("SessionReportsTests.zig");
    _ = @import("SessionScrollbackTests.zig");
    _ = @import("SessionSearchTests.zig");
    _ = @import("SessionShellIntegrationTests.zig");
    _ = @import("SessionTests.zig");
    _ = @import("SessionWarningTests.zig");
    _ = @import("ShellCommandTests.zig");
    _ = @import("StartFailureTests.zig");
    _ = @import("TypedEchoTests.zig");
    _ = @import("TypedNameTests.zig");
    _ = @import("UpaaCoreTests.zig");
    _ = @import("VersionTests.zig");
}
