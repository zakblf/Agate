# The repository is its own Homebrew tap:
#
#   brew tap zakblf/agate https://github.com/zakblf/Agate
#   brew install --HEAD zakblf/agate/agate-mcp
#
# Built from main until Agate has releases to point a version at.
class AgateMcp < Formula
  desc "Agate's tools for an AI, over the Model Context Protocol"
  homepage "https://github.com/zakblf/Agate/blob/main/docs/mcp.md"
  license "AGPL-3.0-only"
  head "https://github.com/zakblf/Agate.git", branch: "main"

  depends_on xcode: ["26.0", :build]
  depends_on :macos

  def install
    cd "Packages/VaultKit" do
      system "swift", "build", "--disable-sandbox", "--configuration", "release", "--product", "agate-mcp"
      bin.install ".build/release/agate-mcp"
    end
  end

  test do
    assert_match "agate-mcp", shell_output("#{bin}/agate-mcp --version")
    # A folder that isn't a vault is refused, and left as it was.
    output = shell_output("#{bin}/agate-mcp --vault #{testpath} 2>&1", 66)
    assert_match "is not an Agate vault", output
    refute_path_exists testpath/".agate"
  end
end
