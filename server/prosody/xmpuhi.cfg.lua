-- xmpuhi development host for Prosody (0.12+).
--
-- scripts/setup.sh installs it (Linux or WSL). By hand, see docs/00-getting-started/SETUP.md:
--   sudo cp server/prosody/xmpuhi.cfg.lua /etc/prosody/conf.d/
--   sudo cp server/certs/localhost.{crt,key} /etc/prosody/certs/
--   sudo chown root:prosody /etc/prosody/certs/localhost.key
--   sudo chmod 640 /etc/prosody/certs/localhost.key
--   sudo prosodyctl check config && sudo systemctl restart prosody
--
-- If the distro's prosody.cfg.lua already declares VirtualHost "localhost",
-- comment that one out so this file is the only definition.

-- Global: TLS is mandatory before authentication (RFC 6120 §5).
-- (Prosody's default is already true; stated here so nobody turns it off.)
c2s_require_encryption = true

VirtualHost "localhost"
    authentication = "internal_hashed"   -- enables SCRAM-SHA-1 as well as PLAIN-over-TLS

    ssl = {
        certificate = "/etc/prosody/certs/localhost.crt";
        key = "/etc/prosody/certs/localhost.key";
        protocol = "tlsv1_2+";            -- allow TLS 1.2 and 1.3
    }
