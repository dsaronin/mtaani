# frozen_string_literal: true

module Mtaani
  module AnsiColor
    ANSI_RESET   = "\u001b[0m"
    ANSI_RED     = "\u001b[0;31m"
    ANSI_GREEN   = "\u001b[0;32m"
    ANSI_YELLOW  = "\u001b[0;33m"
    ANSI_CYAN    = "\u001b[0;36m"
    RED_BOLD     = "\u001b[1;31m"
    GREEN_BOLD   = "\u001b[1;32m"
    CYAN_BOLD    = "\u001b[1;36m"

    def wrap_red(str)        = "#{ANSI_RED}#{str}#{ANSI_RESET}"
    def wrap_red_bold(str)   = "#{RED_BOLD}#{str}#{ANSI_RESET}"
    def wrap_green(str)      = "#{ANSI_GREEN}#{str}#{ANSI_RESET}"
    def wrap_green_bold(str) = "#{GREEN_BOLD}#{str}#{ANSI_RESET}"
    def wrap_yellow(str)     = "#{ANSI_YELLOW}#{str}#{ANSI_RESET}"
    def wrap_cyan(str)       = "#{ANSI_CYAN}#{str}#{ANSI_RESET}"
    def wrap_cyan_bold(str)  = "#{CYAN_BOLD}#{str}#{ANSI_RESET}"
  end
end
