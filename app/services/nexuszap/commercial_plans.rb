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

    def self.account_limits(account)
      assigned = assignment(account)
      return if assigned['plan'].blank?

      effective_limits(assigned)
    end

    def self.integrations_allowed?(account)
      key = assignment(account)['plan']
      key.blank? || catalog.fetch(key).fetch('integrations')
    end

    def self.channel_field(inbox)
      return 'whatsapp' if inbox.whatsapp? || inbox.twilio_whatsapp?

      { 'Channel::Email' => 'email', 'Channel::Instagram' => 'instagram', 'Channel::FacebookPage' => 'messenger' }[inbox.channel_type]
    end

    def self.inbox_capacity_available?(account, inbox)
      return instagram_capacity_available?(account, inbox.channel.instagram_id) if inbox.instagram_direct?
      return integrations_allowed?(account) if inbox.channel_type == 'Channel::Api'

      field = channel_field(inbox)
      field.nil? || capacity_available?(account, field)
    end

    def self.resource_count(account, field)
      case field
      when 'users' then account.account_users.count
      when 'teams' then account.teams.count
      when 'automation_rules' then account.automation_rules.count
      when 'whatsapp'
        account.inboxes.where(channel_type: 'Channel::Whatsapp').count +
          account.inboxes.where(channel_type: 'Channel::TwilioSms', channel_id: account.twilio_sms.where(medium: :whatsapp).select(:id)).count
      when 'email' then account.inboxes.where(channel_type: 'Channel::Email').count
      when 'instagram' then instagram_ids(account).size
      when 'messenger' then account.inboxes.where(channel_type: 'Channel::FacebookPage').count
      end
    end

    def self.instagram_ids(account)
      direct = account.instagram_channels.where(id: account.inboxes.where(channel_type: 'Channel::Instagram').select(:channel_id))
      linked = account.facebook_pages.where(id: account.inboxes.where(channel_type: 'Channel::FacebookPage').select(:channel_id))
      (direct.pluck(:instagram_id) + linked.where.not(instagram_id: [nil, '']).pluck(:instagram_id)).uniq
    end

    def self.instagram_capacity_available?(account, instagram_id)
      limits = account_limits(account)
      return true unless limits

      ids = instagram_ids(account)
      ids.include?(instagram_id) || ids.size < limits.fetch('instagram')
    end

    def self.capacity_available?(account, field)
      limits = account_limits(account)
      limits.nil? || resource_count(account, field) < limits.fetch(field)
    end

    def self.validate_capacity(record, field)
      return unless record.account_id

      account = Account.lock.find(record.account_id)
      return if capacity_available?(account, field)

      resource = I18n.t("super_admin.commercial_plans.fields.#{field}")
      record.errors.add(:base, I18n.t('super_admin.commercial_plans.limit_exceeded', resource: resource))
    end

    def self.usage(account)
      channels = account.inboxes.group(:channel_type).count
      attachment_ids = Attachment.where(account_id: account.id).select(:id)
      storage_bytes = ActiveStorage::Attachment.where(record_type: 'Attachment', name: 'file', record_id: attachment_ids)
                                               .joins(:blob).sum('active_storage_blobs.byte_size')
      {
        'users' => account.account_users.count,
        'whatsapp' => resource_count(account, 'whatsapp'),
        'email' => channels.fetch('Channel::Email', 0),
        'instagram' => resource_count(account, 'instagram'),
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
