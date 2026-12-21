module Nexuszap
  class CommercialPlans
    FIELDS = %w[users whatsapp email instagram messenger storage_gb teams automation_rules].freeze
    ADDONS = %w[users whatsapp email storage_packs social_packs].freeze
    DEFAULTS = {
      'essential' => { 'name' => 'Essencial', 'limits' => FIELDS.zip([1, 1, 1, 0, 0, 5, 0, 0]).to_h, 'integrations' => false },
      'professional' => { 'name' => 'Profissional', 'limits' => FIELDS.zip([3, 1, 1, 1, 1, 10, 3, 5]).to_h, 'integrations' => false },
      'team' => { 'name' => 'Equipe', 'limits' => FIELDS.zip([5, 2, 2, 1, 1, 20, 10, 20]).to_h, 'integrations' => true }
    }.freeze
    CONFIG_PREFIX = 'NEXUSZAP_COMMERCIAL_PLAN_'.freeze
    ACCOUNT_KEY = 'nexuszap_commercial_plan'.freeze

    class InvalidInput < StandardError; end

    def self.catalog
      configs = InstallationConfig.where(name: DEFAULTS.keys.map { |key| config_name(key) }).index_by(&:name)
      DEFAULTS.to_h do |key, default|
        config = configs[config_name(key)]
        [key, config ? config.value : default.deep_dup]
      end
    end

    def self.update_plan!(key, input, admin_id:)
      default = DEFAULTS.fetch(key) { raise InvalidInput }
      name = input[:name].to_s.strip
      raise InvalidInput if name.blank? || name.length > 80

      limits = quantities(input[:limits], FIELDS)
      raise InvalidInput if limits.fetch('users').zero?
      raise InvalidInput unless %w[0 1].include?(input[:integrations].to_s)

      config = InstallationConfig.find_or_create_by!(name: config_name(key)) do |record|
        record.value = default.deep_dup
        record.locked = true
      end
      config.with_lock do
        value = { 'name' => name, 'limits' => limits, 'integrations' => input[:integrations].to_s == '1' }
        previous = config.value
        next if previous.slice('name', 'limits', 'integrations') == value

        value['history'] = Array(previous['history']) + [change_event(admin_id, previous.except('history'), value)]
        config.update!(value: value)
      end
    end

    def self.assignment(account)
      account.internal_attributes[ACCOUNT_KEY] || { 'plan' => nil, 'addons' => ADDONS.index_with(0) }
    end

    def self.assign!(account, key, input, admin_id:)
      raise InvalidInput unless key.blank? || DEFAULTS.key?(key)

      addons = quantities(input, ADDONS)
      raise InvalidInput if key.blank? && addons.values.any?(&:positive?)
      raise InvalidInput if key != 'essential' && addons.fetch('social_packs').positive?

      account.with_lock do
        previous = assignment(account)
        value = { 'plan' => key.presence, 'addons' => addons }
        next if previous.slice('plan', 'addons') == value

        value['history'] = Array(previous['history']) + [change_event(admin_id, previous.except('history'), value)]
        account.update!(internal_attributes: account.internal_attributes.merge(ACCOUNT_KEY => value))
      end
    end

    def self.effective_limits(assignment, catalog: self.catalog)
      plan = catalog[assignment['plan']]
      return unless plan

      addons = assignment.fetch('addons')
      limits = plan.fetch('limits').dup
      %w[users whatsapp email].each { |field| limits[field] += addons.fetch(field) }
      limits['storage_gb'] += 5 * addons.fetch('storage_packs')
      %w[instagram messenger].each { |field| limits[field] += addons.fetch('social_packs') }
      limits
    end

    def self.usage(account)
      channels = account.inboxes.group(:channel_type).count
      attachment_ids = Attachment.where(account_id: account.id).select(:id)
      storage_bytes = ActiveStorage::Attachment.where(record_type: 'Attachment', name: 'file', record_id: attachment_ids)
                                               .joins(:blob).sum('active_storage_blobs.byte_size')
      {
        'users' => account.account_users.count,
        'whatsapp' => channels.fetch('Channel::Whatsapp', 0),
        'email' => channels.fetch('Channel::Email', 0),
        'instagram' => channels.fetch('Channel::Instagram', 0),
        'messenger' => channels.fetch('Channel::FacebookPage', 0),
        'storage_gb' => storage_bytes.fdiv(1_000_000_000),
        'teams' => account.teams.count,
        'automation_rules' => account.automation_rules.count
      }
    end

    def self.quantities(input, fields)
      raise InvalidInput unless input.respond_to?(:fetch)

      fields.to_h do |field|
        value = input.fetch(field, nil).to_s
        raise InvalidInput unless value.match?(/\A[0-9]{1,9}\z/)

        [field, value.to_i]
      end
    end

    def self.config_name(key)
      "#{CONFIG_PREFIX}#{key.upcase}"
    end

    def self.change_event(admin_id, previous, current)
      { 'admin_id' => admin_id, 'at' => Time.current.iso8601, 'previous' => previous, 'current' => current.deep_dup }
    end

    private_class_method :quantities, :config_name, :change_event
  end
end
