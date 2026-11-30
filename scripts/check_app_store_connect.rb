#!/usr/bin/env ruby
# frozen_string_literal: true

# Checks the App Store Connect setup before the TestFlight build starts, so a
# wrong secret or a missing account step fails in seconds with a clear message
# instead of halfway through signing.
#
#   ruby scripts/check_app_store_connect.rb            # full check (CI)
#   ruby scripts/check_app_store_connect.rb --offline  # only the secret formats
#
# Reads ASC_KEY_ID, ASC_ISSUER_ID, ASC_KEY_P8 and APPLE_TEAM_ID. Never prints
# secret values. Uses only Ruby's standard library.

require "base64"
require "json"
require "net/http"
require "openssl"
require "uri"

API = "https://api.appstoreconnect.apple.com"

$errors = []
$warnings = []

def fail_with(title, message)
  $errors << [title, message]
end

def warn_with(title, message)
  $warnings << [title, message]
end

def annotate_and_exit
  $warnings.each { |title, message| puts "::warning title=#{title}::#{message}" }
  $errors.each { |title, message| puts "::error title=#{title}::#{message}" }
  if $errors.empty?
    puts "App Store Connect check passed."
    exit 0
  end
  exit 1
end

def env(name)
  ENV[name].to_s.strip
end

# Key ID: 10 characters. Accept "AuthKey_XXXXXXXXXX.p8" too, since that is the file name people copy.
def normalized_key_id
  env("ASC_KEY_ID").sub(/\AAuthKey_/, "").sub(/\.p8\z/, "")
end

def check_formats
  key_id = normalized_key_id
  issuer = env("ASC_ISSUER_ID")
  team = env("APPLE_TEAM_ID")

  unless key_id.match?(/\A[A-Z0-9]{10}\z/)
    fail_with("ASC_KEY_ID", "ASC_KEY_ID should be the 10-character Key ID from App Store Connect › Users and Access › Integrations › Team Keys (it has #{key_id.length} characters).")
  end

  unless issuer.match?(/\A\h{8}-\h{4}-\h{4}-\h{4}-\h{12}\z/)
    hint = issuer.match?(/\A[A-Z0-9]{10}\z/) ? " It looks like a Key ID or Team ID." : ""
    fail_with("ASC_ISSUER_ID", "ASC_ISSUER_ID should be the Issuer ID (a UUID like 57246542-96fe-1a63-e053-0824d011072a) shown above the Team Keys table.#{hint}")
  end

  unless team.match?(/\A[A-Z0-9]{10}\z/)
    fail_with("APPLE_TEAM_ID", "APPLE_TEAM_ID should be the 10-character Team ID from developer.apple.com › Account › Membership details.")
  end

  key = parse_key
  [key_id, issuer, key]
end

def parse_key
  raw = env("ASC_KEY_P8")
  pem = raw.include?("BEGIN PRIVATE KEY") ? raw : (Base64.decode64(raw) rescue "")
  pem = pem.gsub("\\n", "\n")
  # Secrets pasted on one line lose their line breaks; rebuild the PEM layout.
  if pem.include?("BEGIN PRIVATE KEY") && !pem.include?("\n")
    body = pem.sub("-----BEGIN PRIVATE KEY-----", "").sub("-----END PRIVATE KEY-----", "").gsub(/\s+/, "")
    pem = "-----BEGIN PRIVATE KEY-----\n#{body.scan(/.{1,64}/).join("\n")}\n-----END PRIVATE KEY-----\n"
  end
  key = OpenSSL::PKey.read(pem)
  unless key.is_a?(OpenSSL::PKey::EC) && key.group.curve_name == "prime256v1"
    fail_with("ASC_KEY_P8", "ASC_KEY_P8 is a key, but not an App Store Connect API key (expected an EC P-256 key from an AuthKey_….p8 file).")
    return nil
  end
  key
rescue OpenSSL::PKey::PKeyError, ArgumentError
  fail_with("ASC_KEY_P8", "ASC_KEY_P8 can't be read as a private key. Paste the whole AuthKey_….p8 file, including the BEGIN PRIVATE KEY and END PRIVATE KEY lines.")
  nil
end

def b64url(data)
  Base64.urlsafe_encode64(data, padding: false)
end

# A Team Key token names the issuer; an Individual Key token says sub: "user".
def token(key_id, issuer, key, individual: false)
  header = { alg: "ES256", kid: key_id, typ: "JWT" }
  now = Time.now.to_i
  payload = { iat: now - 30, exp: now + 300, aud: "appstoreconnect-v1" }
  payload = individual ? payload.merge(sub: "user") : payload.merge(iss: issuer)
  signing_input = "#{b64url(header.to_json)}.#{b64url(payload.to_json)}"
  der = key.sign(OpenSSL::Digest.new("SHA256"), signing_input)
  # JWT wants the raw 64-byte r||s signature, OpenSSL returns DER.
  r, s = OpenSSL::ASN1.decode(der).value.map { |int| int.value.to_s(2).rjust(32, "\x00".b) }
  "#{signing_input}.#{b64url(r + s)}"
end

def get(path, jwt)
  uri = URI("#{API}#{path}")
  request = Net::HTTP::Get.new(uri)
  request["Authorization"] = "Bearer #{jwt}"
  response = Net::HTTP.start(uri.host, uri.port, use_ssl: true, open_timeout: 15, read_timeout: 30) do |http|
    http.request(request)
  end
  body = JSON.parse(response.body.to_s) rescue {}
  [response.code.to_i, body]
end

def apple_error(body)
  error = Array(body["errors"]).first || {}
  [error["code"], error["title"], error["detail"]].compact.join(": ")
end

def check_api(key_id, issuer, key, bundle_id)
  jwt = token(key_id, issuer, key)

  status, body = get("/v1/apps?filter[bundleId]=#{URI.encode_www_form_component(bundle_id)}&limit=5", jwt)
  case status
  when 200
    app = Array(body["data"]).find { |item| item.dig("attributes", "bundleId") == bundle_id }
    if app
      puts "App record found: #{app.dig('attributes', 'name')} (#{bundle_id})."
      report_recent_builds(app["id"], jwt)
    else
      fail_with("App record missing", "The API key works, but App Store Connect has no app with bundle ID #{bundle_id}. Create it under Apps › + › New App with exactly this bundle ID (guide step 2).")
    end
  when 401
    individual_status, = get("/v1/apps?limit=1", token(key_id, issuer, key, individual: true))
    if individual_status == 200
      fail_with("Individual API key", "ASC_KEY_ID and ASC_KEY_P8 are an Individual Key, which can't create signing certificates for the team. Create a Team Key with the Admin role (App Store Connect › Users and Access › Integrations › App Store Connect API › Team Keys) and put its Key ID, the Issuer ID above that table and its .p8 into the three ASC_ secrets.")
      return
    end
    fail_with("API key rejected", "Apple rejected the API key (#{apple_error(body)}). The Key ID, Issuer ID and .p8 file don't belong together, or the key was revoked. In App Store Connect › Users and Access › Integrations › App Store Connect API › Team Keys, check that ASC_KEY_ID matches the Key ID column of the key whose .p8 is in ASC_KEY_P8, and that ASC_ISSUER_ID matches the Issuer ID above the table. Keys under Individual Keys don't work here; use a Team Key.")
    return
  when 403
    fail_with("API key not allowed", "The API key can't read apps (#{apple_error(body)}). Give the key the Admin role, or create a new Team Key with Admin access.")
    return
  else
    fail_with("App Store Connect API", "Unexpected answer #{status} from App Store Connect (#{apple_error(body)}). Try again later; if it keeps failing, check developer.apple.com/system-status.")
    return
  end

  status, body = get("/v1/certificates?limit=1", jwt)
  if status == 403
    fail_with("API key role", "The API key can't manage certificates (#{apple_error(body)}). It needs the Admin role so the workflow can create the App Store certificate and profile.")
  elsif status != 200
    warn_with("Certificates", "Couldn't list certificates (#{status}: #{apple_error(body)}).")
  end

  status, body = get("/v1/bundleIds?filter[identifier]=#{URI.encode_www_form_component(bundle_id)}&include=bundleIdCapabilities&limit=20", jwt)
  return unless status == 200

  record = Array(body["data"]).find { |item| item.dig("attributes", "identifier") == bundle_id }
  unless record
    fail_with("App ID missing", "No App ID #{bundle_id} under Certificates, Identifiers & Profiles. Register it with iCloud and Game Center turned on (guide step 1).")
    return
  end
  ids = Array(record.dig("relationships", "bundleIdCapabilities", "data")).map { |ref| ref["id"] }
  types = Array(body["included"]).select { |item| item["type"] == "bundleIdCapabilities" && ids.include?(item["id"]) }
                                 .map { |item| item.dig("attributes", "capabilityType") }
  puts "App ID capabilities: #{types.sort.join(', ')}"
  if types.empty?
    warn_with("App ID capabilities", "Couldn't read the capabilities of #{bundle_id}; make sure iCloud and Game Center are ticked.")
    return
  end
  unless types.include?("ICLOUD")
    fail_with("iCloud capability", "The App ID #{bundle_id} doesn't have iCloud turned on; the app's cloud save needs it. In Certificates, Identifiers & Profiles › Identifiers › #{bundle_id}, tick iCloud (no CloudKit needed), Save, then run TestFlight with 'Recreate the provisioning profile' ticked.")
  end
  unless types.include?("GAME_CENTER")
    warn_with("Game Center capability", "Game Center isn't listed for the App ID #{bundle_id}. If the build fails on the game-center entitlement, tick Game Center on the App ID and recreate the profile.")
  end
rescue SocketError, Net::OpenTimeout, Net::ReadTimeout, OpenSSL::SSL::SSLError, Errno::ECONNREFUSED => e
  warn_with("App Store Connect API", "Couldn't reach App Store Connect to check the key (#{e.class}). Continuing.")
end

# Lists the last few uploads and Apple's processing state, so a build Apple
# rejected after upload shows up here instead of only in an email.
def report_recent_builds(app_id, jwt)
  status, body = get("/v1/builds?filter[app]=#{app_id}&sort=-uploadedDate&limit=3&fields[builds]=version,processingState,uploadedDate", jwt)
  return unless status == 200

  builds = Array(body["data"]).map { |item| item["attributes"] || {} }
  if builds.empty?
    puts "No builds uploaded yet."
    return
  end
  builds.each do |build|
    puts "Build #{build['version']}: #{build['processingState']} (uploaded #{build['uploadedDate']})"
  end
  builds.select { |build| build["processingState"] == "INVALID" }.each do |build|
    warn_with("Build #{build['version']} rejected", "Apple marked build #{build['version']} as invalid after upload. The reason is in the email App Store Connect sent to the account holder.")
  end
end

def bundle_id
  xcconfig = File.read(File.expand_path("../Config/App.xcconfig", __dir__))
  xcconfig[/^APP_BUNDLE_ID\s*=\s*(\S+)/, 1]
end

key_id, issuer, key = check_formats
check_api(key_id, issuer, key, bundle_id) if $errors.empty? && !ARGV.include?("--offline")
annotate_and_exit
