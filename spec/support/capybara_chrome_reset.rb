require "capybara/selenium/driver"

# Capybara 3.40.0 ends ChromeDriver#reset! with the DevTools call
# Storage.clearDataForOrigin(origin: "*"). Chrome 158 rejects "*" with
# "invalid argument: * is not a valid URL", so every system spec errors in
# teardown. This mirrors the upstream fix (teamcapybara/capybara#2868, merged
# after 3.40.0): when Chrome rejects "*", clear all cookies and the local
# storage of the page being reset. The upstream fix adds the private method
# #clear_browser_data, so this patch stops applying once Capybara ships it;
# delete this file when Capybara is upgraded past 3.40.0.
module ChromeStorageResetFallback
  def reset!
    @storage_reset_origin = storage_reset_origin
    super
  ensure
    @storage_reset_origin = nil
  end

  private

  def execute_cdp(cmd, params = {})
    super
  rescue Selenium::WebDriver::Error::InvalidArgumentError
    raise unless cmd == "Storage.clearDataForOrigin" && params[:origin] == "*"

    super("Network.clearBrowserCookies")
    if @storage_reset_origin && params[:storageTypes].to_s.include?("local_storage")
      super(cmd, origin: @storage_reset_origin, storageTypes: "local_storage")
    end
  end

  def storage_reset_origin
    return unless @browser

    origin = Addressable::URI.parse(current_url)&.origin
    origin if origin&.start_with?("http")
  rescue Selenium::WebDriver::Error::WebDriverError
    nil
  end
end

unless Capybara::Selenium::Driver::ChromeDriver.private_method_defined?(:clear_browser_data)
  Capybara::Selenium::Driver::ChromeDriver.prepend(ChromeStorageResetFallback)
end
