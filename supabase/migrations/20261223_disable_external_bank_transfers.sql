-- Enforce closed-loop Pay Lenses wallet model: disable external bank transfer RPC for clients.
-- Target project: PayLense (fefreohwplsslphubodq)
-- Wallet-to-wallet transfers via phone number Wallet ID (`transfer_wallet_by_phone`) remain enabled.

REVOKE ALL ON FUNCTION public.execute_wallet_transfer(numeric, text, text, text, text, text) FROM PUBLIC, anon, authenticated;
