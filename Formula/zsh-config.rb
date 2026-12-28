class ZshConfig < Formula
  desc "Professional ZSH configuration with modular structure and lazy-loading secrets"
  homepage "https://www.npmjs.com/package/@vish288/zsh-config"
  url "https://registry.npmjs.org/@vish288/zsh-config/-/zsh-config-1.8.12.tgz"
  sha256 "ca5d2395c734ff76d3e48d9a9ef4b0f69531fec806e4de1912f7434671e5e5ef"
  license "MIT"

  depends_on "zsh"
  depends_on "mise"
  depends_on "fzf"
  depends_on "zoxide"

  def install
    # Install configuration files to share directory
    (share/"zsh-config").install Dir["*"]
  end

  def post_install
    ohai "zsh-config installed to #{share}/zsh-config"
    ohai "Run 'zsh-config-install' to set up your configuration"
  end

  def caveats
    <<~EOS
      To complete installation, run:
        zsh-config-install

      Or manually:
        cd #{share}/zsh-config && ./install.zsh

      This will:
        - Back up existing zsh configuration
        - Create symlinks for .zshrc, .zprofile, .p10k.zsh
        - Install Oh My Zsh and plugins if missing

      To uninstall:
        cd #{share}/zsh-config && ./uninstall.zsh
    EOS
  end

  test do
    assert_predicate share/"zsh-config/zshrc", :exist?
    assert_predicate share/"zsh-config/install.zsh", :executable?
  end
end
