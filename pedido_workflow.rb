# Sistema de gestion operativa S&C
# Servicio de transicion de estados del Pedido.
# Ruby puro: no depende de Rails ni de ActiveRecord.

module PedidoWorkflow
  STATES = %w[nuevo cita_confirmada dupla_formada seleccionada colocado].freeze

  ALLOWED_TRANSITIONS = {
    'nuevo'           => %w[cita_confirmada],
    'cita_confirmada' => %w[dupla_formada],
    'dupla_formada'   => %w[seleccionada],
    'seleccionada'    => %w[colocado],
    'colocado'        => []
  }.freeze

  ROLE_PERMISSIONS = {
    'operaciones' => [
      %w[nuevo           cita_confirmada],
      %w[seleccionada    colocado]
    ],
    'headhunter' => [
      %w[cita_confirmada dupla_formada],
      %w[dupla_formada   seleccionada]
    ]
  }.freeze

  Pedido = Struct.new(:id, :state, :assigned_candidate_id, keyword_init: true)
  User   = Struct.new(:id, :role, :area, keyword_init: true)

  Result = Struct.new(:ok, :error_code, :error_message, :pedido, keyword_init: true) do
    def success?; ok; end
    def failure?; !ok; end
  end

  class TransitionLog
    def initialize
      @entries = []
    end

    def record(entry)
      @entries << entry
      entry
    end

    def all
      @entries.dup
    end
  end

  class Transition
    def initialize(pedido:, to_state:, user:, transition_log:, reason: nil, clock: Time)
      @pedido = pedido
      @to_state = to_state
      @user = user
      @transition_log = transition_log
      @reason = reason
      @clock = clock
    end

    def call
      return failure(:unknown_state,
        "Estado destino desconocido: '#{@to_state}'") unless known_state?

      return failure(:invalid_transition,
        "Transicion no permitida: #{@pedido.state} -> #{@to_state}") unless transition_allowed?

      return failure(:unauthorized_role,
        "El rol '#{@user.role}' no puede ejecutar #{@pedido.state} -> #{@to_state}") unless role_allowed?

      return failure(:business_rule_violation,
        "No se puede marcar 'colocado' sin candidata asignada al pedido") unless business_rules_ok?

      apply_transition
      success
    end

    private

    def known_state?
      STATES.include?(@to_state)
    end

    def transition_allowed?
      ALLOWED_TRANSITIONS.fetch(@pedido.state, []).include?(@to_state)
    end

    def role_allowed?
      ROLE_PERMISSIONS.fetch(@user.role, []).any? do |from, to|
        from == @pedido.state && to == @to_state
      end
    end

    def business_rules_ok?
      return true unless @to_state == 'colocado'
      !@pedido.assigned_candidate_id.nil?
    end

    def apply_transition
      from_state = @pedido.state
      @pedido.state = @to_state
      @transition_log.record(
        order_id:             @pedido.id,
        from_state:           from_state,
        to_state:             @to_state,
        performed_by_user_id: @user.id,
        performed_by_area:    @user.area,
        reason:               @reason,
        occurred_at:          @clock.now.utc
      )
    end

    def success
      Result.new(ok: true, pedido: @pedido)
    end

    def failure(code, message)
      Result.new(ok: false, error_code: code, error_message: message, pedido: @pedido)
    end
  end
end

# ----------------------------------------------------------------------------
# Ejemplos de uso
# ----------------------------------------------------------------------------
if $PROGRAM_NAME == __FILE__
  log         = PedidoWorkflow::TransitionLog.new
  operaciones = PedidoWorkflow::User.new(id: 7, role: 'operaciones', area: 'operacion')
  ventas      = PedidoWorkflow::User.new(id: 3, role: 'ventas',      area: 'comercial')

  # 1. Caso exitoso: operaciones confirma la cita.
  pedido_ok = PedidoWorkflow::Pedido.new(id: 101, state: 'nuevo', assigned_candidate_id: nil)
  r1 = PedidoWorkflow::Transition.new(pedido: pedido_ok, to_state: 'cita_confirmada', user: operaciones, transition_log: log).call
  puts "Exito:              success?=#{r1.success?}  estado=#{pedido_ok.state}"

  # 2. Fallo por salto de estado: de 'nuevo' no se puede ir directo a 'colocado'.
  pedido_jump = PedidoWorkflow::Pedido.new(id: 102, state: 'nuevo', assigned_candidate_id: 55)
  r2 = PedidoWorkflow::Transition.new(pedido: pedido_jump, to_state: 'colocado', user: operaciones, transition_log: log).call
  puts "Fallo (salto):      success?=#{r2.success?}  #{r2.error_code} - #{r2.error_message}"

  # 3. Fallo por rol no autorizado: 'ventas' no puede avanzar el flujo.
  pedido_role = PedidoWorkflow::Pedido.new(id: 103, state: 'cita_confirmada', assigned_candidate_id: nil)
  r3 = PedidoWorkflow::Transition.new(pedido: pedido_role, to_state: 'dupla_formada', user: ventas, transition_log: log).call
  puts "Fallo (rol):        success?=#{r3.success?}  #{r3.error_code} - #{r3.error_message}"

  # 4. Fallo por regla de negocio: no se puede colocar sin candidata asignada.
  pedido_rule = PedidoWorkflow::Pedido.new(id: 104, state: 'seleccionada', assigned_candidate_id: nil)
  r4 = PedidoWorkflow::Transition.new(pedido: pedido_rule, to_state: 'colocado', user: operaciones, transition_log: log).call
  puts "Fallo (regla):      success?=#{r4.success?}  #{r4.error_code} - #{r4.error_message}"
end
