import time
import random
import re
from curl_cffi import requests
from playwright.sync_api import sync_playwright

class PokemonCenterBotCA:
    def __init__(self, sku, proxy_url=None):
        self.sku = sku
        self.proxy = proxy_url
        self.base_url = "https://www.pokemoncenter.com/en-ca"
        self.product_url = f"{self.base_url}/product/{sku}"
        
        # Headers mimicking Chrome 120 to pass DataDome TLS checks 
        self.monitor_headers = {
            "User-Agent": "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36",
            "Accept": "text/html,application/xhtml+xml,application/xml;q=0.9,image/avif,image/webp,*/*;q=0.8",
            "Accept-Language": "en-CA,en;q=0.9",
        }

    def monitor_stock(self):
        """
        Uses curl_cffi to check stock status without triggering simple WAF blocks.
        Mimics a real browser TLS handshake (impersonate='chrome120').
        """
        print(f"[*] Monitoring SKU: {self.sku} via curl_cffi...")
        
        while True:
            try:
                # Impersonate Chrome 120 to bypass TLS Fingerprinting (JA3) [16]
                response = requests.get(
                    self.product_url, 
                    headers=self.monitor_headers,
                    impersonate="chrome120",
                    proxies={"https": self.proxy} if self.proxy else None,
                    timeout=10
                )
                
                if response.status_code == 403:
                    print("[!] Blocked by DataDome (Error 403). Rotate Proxy.")
                    time.sleep(60)
                    continue

                # Basic parsing for "Add to Cart" availability
                # Note: Production bots parse the JSON blob inside <script id="__NEXT_DATA__">
                if '"availability":"InStock"' in response.text or "Add to Cart" in response.text:
                    print("[!] Item IN STOCK! Initializing checkout...")
                    return True
                else:
                    print(f"[-] OOS. Sleeping...")
                    # Randomize delay to avoid behavioral detection 
                    time.sleep(random.uniform(5, 15)) 

            except Exception as e:
                print(f"[!] Monitor Error: {e}")
                time.sleep(10)

    def checkout_flow(self):
        """
        Launches Playwright to handle the visual checkout, Global-e redirect, 
        and Adyen iframe injection.
        """
        with sync_playwright() as p:
            # Launch options for stealth 
            browser = p.chromium.launch(headless=False, args=["--disable-blink-features=AutomationControlled"])
            context = browser.new_context(
                viewport={"width": 1920, "height": 1080},
                user_agent=self.monitor_headers["User-Agent"]
            )
            page = context.new_page()

            try:
                print("[*] Navigating to product page...")
                page.goto(self.product_url)

                # Check for Queue-it 
                if "queue-it.net" in page.url:
                    print("[!] Detected Queue-it. Pausing for manual interaction or token turn.")
                    # In a real scenario, this would wait for the queue to pop
                    page.wait_for_url(f"*{self.base_url}*", timeout=3600000) 

                # Click Add to Cart
                # Using robust selectors (e.g. data-testid) rather than dynamic classes
                page.get_by_test_id("add-to-cart-button").click()
                print("[+] Added to cart.")
                time.sleep(1)

                # Navigate to Checkout
                page.goto(f"{self.base_url}/cart")
                page.get_by_role("button", name="Checkout").click()

                # Handle Global-e Redirect (Specific to Canada) 
                print("[*] Waiting for redirect to Global-e...")
                page.wait_for_url("https://web.global-e.com/**")
                print("[+] Redirected to Global-e checkout.")

                # Wait for form load
                page.wait_for_selector("#checkout-form", timeout=15000)

                # Fill standard fields
                page.locator("#email").fill("buyer@example.com")
                page.locator("#shipping_firstName").fill("Ash")
                page.locator("#shipping_lastName").fill("Ketchum")
                
                # Address Jigging Example [30]
                # Modifying address slightly to avoid duplicate order cancellations
                jigged_address = f"Unit {random.randint(1, 99)} - 123 Maple St"
                page.locator("#shipping_address1").fill(jigged_address)
                
                # Handling Global-e / Adyen Iframes 
                # Payment fields are often inside nested iframes for PCI compliance
                print("[*] Locating payment iframe...")
                
                # We need to find the specific iframe containing the card number
                # This selector is hypothetical and changes based on Global-e updates
                payment_frame = page.frame_locator("iframe")
                
                if payment_frame:
                    print("[+] Found payment frame. Filling details...")
                    payment_frame.locator("#encryptedCardNumber").fill("4242424242424242")
                    payment_frame.locator("#encryptedExpiryDate").fill("12/30")
                    payment_frame.locator("#encryptedSecurityCode").fill("123")
                else:
                    print("[!] Could not locate payment iframe automatically.")

                print("[*] Script complete. Press Enter to close browser...")
                input()

            except Exception as e:
                print(f"[!] Checkout Failed: {e}")
                # Keep browser open for debugging
                time.sleep(300)
            finally:
                browser.close()

if __name__ == "__main__":
    # Example usage
    # SKU for a dummy item or the target ETB
    TARGET_SKU = "290-85739" 
    
    bot = PokemonCenterBotCA(sku=TARGET_SKU)
    
    # 1. Monitor loop
    if bot.monitor_stock():
        # 2. Trigger checkout
        bot.checkout_flow()
