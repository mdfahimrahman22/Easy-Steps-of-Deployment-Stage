-- Network sessions and their TLS state. Unencrypted sessions are listed first.
SELECT a.datname, a.usename, a.client_addr, s.ssl, s.version, count(*)
FROM pg_stat_activity a
JOIN pg_stat_ssl s USING (pid)
WHERE a.client_addr IS NOT NULL
GROUP BY 1, 2, 3, 4, 5
ORDER BY s.ssl, 6 DESC;
