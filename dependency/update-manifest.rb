#!/usr/bin/env ruby
# Adds one node dependency to manifest.yml following the buildpacks-ci rules:
#   remove_all             -> only the new version stays per line and stack
#   keep_latest_released   -> the newest existing version stays next to the new one
# A "line" is all entries with the same major version; every stack is handled on its own.
# Rewritten with Ruby's YAML emitter (as the Concourse pipeline did) to keep diffs minimal.
require 'date'
require 'optparse'
require 'yaml'

opts = {}
OptionParser.new do |o|
  %w[version stack uri sha256 source-url source-sha256 line removal-strategy deprecation-date deprecation-link].each do |key|
    o.on("--#{key} VALUE") { |v| opts[key] = v }
  end
end.parse!

path = File.expand_path('../manifest.yml', __dir__)
manifest = YAML.load_file(path, permitted_classes: [Date, Time])

version = opts.fetch('version')
stack = opts.fetch('stack')
strategy = opts.fetch('removal-strategy')
key = ->(v) { v.to_s.split('.').map(&:to_i) }
major = ->(v) { key[v].first }

new_dep = {
  'name' => 'node',
  'version' => version,
  'uri' => opts.fetch('uri'),
  'sha256' => opts.fetch('sha256'),
  'cf_stacks' => [stack],
  'source' => opts.fetch('source-url'),
  'source_sha256' => opts.fetch('source-sha256')
}

deps = manifest['dependencies']
same = deps.select { |d| d['name'] == 'node' && major[d['version']] == major[version] && d['cf_stacks'] == [stack] }
newest = same.max_by { |d| key[d['version']] }

if newest && (key[newest['version']] <=> key[version]) == 1
  puts "newer node #{major[version]}.x already present for #{stack}, nothing to do"
else
  kept = strategy == 'keep_latest_released' && newest && newest['version'] != version ? [newest] : []
  deps = (deps - same) + kept + [new_dep]
  manifest['dependencies'] = deps.each_with_index
                                 .sort_by { |d, i| [d['name'], key[d['version']], d['cf_stacks'], i] }
                                 .map(&:first)
end

date = opts['deprecation-date'].to_s
link = opts['deprecation-link'].to_s
unless date.empty? || link.empty?
  line = opts.fetch('line').downcase
  dates = manifest.fetch('dependency_deprecation_dates', [])
                  .reject { |d| d['version_line'] == line && d['name'] == 'node' }
  dates << { 'version_line' => line, 'name' => 'node', 'date' => Date.parse(date), 'link' => link }
  manifest['dependency_deprecation_dates'] = dates.sort_by { |d| [d['name'], d['version_line']] }
end

File.write(path, manifest.to_yaml)
