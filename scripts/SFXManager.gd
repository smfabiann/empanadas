extends Node
## Autoload singleton para efectos de sonido.
## Permite asignar AudioStreams desde el Inspector (scenes/SFXManager.tscn)
## y usa sonidos procedurales como fallback cuando un slot está vacío.

@export_group("Ambiente")
## Audio de ambiente nocturno en loop (si está vacío, usa el ambiente procedural)
@export var ambience_sound: AudioStream = null
## Volumen por defecto del ambiente nocturno en dB
@export_range(-40.0, 6.0, 0.5) var ambience_volume_db: float = -20.0

@export_group("Interacción y Cocina")
## Sonido al recoger/agarrar ítems, usar monitor o abrir puerta del baño
@export var pickup_sound: AudioStream = null
## Volumen de pickup_sound en dB
@export_range(-40.0, 6.0, 0.5) var pickup_volume_db: float = -6.0
## Tiempo (en segundos) sin recoger ítems para reiniciar el pitch/velocidad del combo
@export_range(0.2, 3.0, 0.05) var pickup_combo_reset_sec: float = 0.85
## Incremento de pitch_scale por cada recogida consecutiva (sube tono y velocidad)
@export_range(0.01, 0.25, 0.01) var pickup_pitch_step: float = 0.08
## Límite máximo de pitch_scale al spamear recogidas
@export_range(1.1, 3.0, 0.05) var pickup_max_pitch: float = 1.85
## Sonido al soltar ítems
@export var drop_sound: AudioStream = null
## Volumen de drop_sound en dB
@export_range(-40.0, 6.0, 0.5) var drop_volume_db: float = -6.0

@export_group("Economía y UI")
## Caja registradora / sonido al cobrar
@export var cash_sound: AudioStream = null
## Volumen de cash_sound en dB
@export_range(-40.0, 6.0, 0.5) var cash_volume_db: float = -6.0
## Sonido de pedido incorrecto / error
@export var incorrect_sound: AudioStream = null
## Volumen de incorrect_sound en dB
@export_range(-40.0, 6.0, 0.5) var incorrect_volume_db: float = -6.0

@export_group("NPCs y Eventos")
## Timbre / aviso cuando llega un cliente al mostrador
@export var npc_arrive_sound: AudioStream = null
## Volumen de npc_arrive_sound en dB
@export_range(-40.0, 6.0, 0.5) var npc_arrive_volume_db: float = -6.0

@export_group("Anomalías y Terror")
## Sonido de tensión/glitch para anomalías y asaltante
@export var tense_anger_sound: AudioStream = null
## Volumen de tense_anger_sound en dB
@export_range(-40.0, 6.0, 0.5) var tense_anger_volume_db: float = -6.0

var _players: Array[AudioStreamPlayer] = []
const POOL_SIZE := 6

## Estado del combo de pitch/velocidad al spamear play_pickup
var _pickup_combo_count: int = 0
var _pickup_last_time_ms: int = 0


## Reproductor dedicado al ambiente nocturno en loop (no usa el pool de efectos)
var _ambience_player: AudioStreamPlayer = null
var _ambience_should_play: bool = false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	for i in POOL_SIZE:
		var player := AudioStreamPlayer.new()
		player.bus = "Master"
		player.volume_db = -6.0
		add_child(player)
		_players.append(player)


# =========================================================
#  AMBIENTE Y EFECTOS DE LA ECONOMÍA / EVENTOS (v0.124)
# =========================================================

## Caja registradora: "ka-ching" al cobrar
func play_cash() -> void:
	if _play_stream(cash_sound, cash_volume_db):
		return
	_play_sequence([1318.5, 1760.0, 2093.0], 0.05)


## Plata perdida (robo o estafa)
func play_money_lost() -> void:
	_play_sequence([392.0, 311.1, 233.1], 0.12)


## Chapoteo al mojar el pan en la olla
func play_splash() -> void:
	_play_noise_burst(0.28, 0.35)


## Bocina de moto del Rappi
func play_moto_horn() -> void:
	_play_sequence([466.2, 466.2, 587.3], 0.11)


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_IN:
		call_deferred("_recover_audio_on_focus")


func _recover_audio_on_focus() -> void:
	var devices := AudioServer.get_output_device_list()
	if AudioServer.output_device != "Default" and not devices.has(AudioServer.output_device):
		AudioServer.output_device = "Default"
	if _ambience_should_play and _ambience_player != null and not _ambience_player.playing:
		_ambience_player.play()


## Inicia el ambiente nocturno en loop.
## Usa `ambience_sound` si está asignado en el Inspector; si no, genera el ambiente procedural.
func start_ambience(volume_db: float = INF) -> void:
	_ambience_should_play = true
	var target_volume := ambience_volume_db if is_inf(volume_db) else volume_db
	var target_stream: AudioStream = ambience_sound if ambience_sound != null else _build_ambience_stream()
	if target_stream is AudioStreamOggVorbis or target_stream is AudioStreamMP3:
		target_stream.loop = true
	if _ambience_player == null:
		_ambience_player = AudioStreamPlayer.new()
		_ambience_player.bus = "Master"
		add_child(_ambience_player)
	if _ambience_player.stream != target_stream:
		_ambience_player.stream = target_stream
	_ambience_player.volume_db = target_volume
	if not _ambience_player.playing:
		_ambience_player.play()


func stop_ambience() -> void:
	_ambience_should_play = false
	if _ambience_player and _ambience_player.playing:
		_ambience_player.stop()


func is_ambience_playing() -> bool:
	return _ambience_player != null and _ambience_player.playing


func _build_ambience_stream() -> AudioStreamWAV:
	var rate := 11025
	var seconds := 6.0
	var count := int(rate * seconds)
	var data := PackedByteArray()
	data.resize(count * 2)
	var rng := RandomNumberGenerator.new()
	rng.seed = 4242
	var lp := 0.0
	for i in count:
		var t := float(i) / rate
		# Zumbido eléctrico de 50 Hz (red chilena) con armónico
		var hum := sin(TAU * 50.0 * t) * 0.10 + sin(TAU * 100.0 * t) * 0.05
		# Ruido de ciudad lejana: ruido blanco filtrado (paso bajo simple)
		lp = lerpf(lp, rng.randf_range(-1.0, 1.0), 0.04)
		var city := lp * 0.35
		# Grillos: ráfagas cortas de 4.2 kHz dos veces por segundo
		var cricket := 0.0
		var phase := fmod(t * 2.0, 1.0)
		if phase < 0.12 and fmod(t * 30.0, 1.0) < 0.5:
			cricket = sin(TAU * 4200.0 * t) * 0.05
		var sample := clampf(hum + city + cricket, -1.0, 1.0)
		data.encode_s16(i * 2, int(sample * 32767.0 * 0.6))
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = rate
	wav.stereo = false
	wav.data = data
	wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
	wav.loop_begin = 0
	wav.loop_end = count
	return wav


## Ráfaga corta de ruido con decaimiento (chapoteos, golpes)
func _play_noise_burst(duration: float, amplitude: float) -> void:
	var player := _get_available_player()
	if player == null:
		return
	var stream := AudioStreamGenerator.new()
	stream.mix_rate = 22050.0
	stream.buffer_length = duration + 0.05
	player.stream = stream
	player.play()
	var playback: AudioStreamGeneratorPlayback = player.get_stream_playback()
	if playback == null:
		return
	var sample_count := int(22050.0 * duration)
	var lp := 0.0
	for i in sample_count:
		var env := pow(1.0 - float(i) / sample_count, 2.0)
		lp = lerpf(lp, randf_range(-1.0, 1.0), 0.25)
		var v := lp * amplitude * env
		playback.push_frame(Vector2(v, v))


func play_pickup() -> void:
	var now_ms := Time.get_ticks_msec()
	var reset_ms := int(pickup_combo_reset_sec * 1000.0)
	if _pickup_last_time_ms > 0 and (now_ms - _pickup_last_time_ms) <= reset_ms:
		_pickup_combo_count += 1
	else:
		_pickup_combo_count = 0
	_pickup_last_time_ms = now_ms

	var pitch_scale := minf(1.0 + float(_pickup_combo_count) * pickup_pitch_step, pickup_max_pitch)
	if _play_stream(pickup_sound, pickup_volume_db, pitch_scale):
		return
	_play_tone(660.0 * pitch_scale, maxf(0.03, 0.08 / pitch_scale))


func play_correct() -> void:
	_play_sequence([523.25, 659.25, 783.99], 0.08)


func play_victory() -> void:
	_play_sequence([523.25, 659.25, 783.99, 1046.50], 0.12)


func play_incorrect() -> void:
	if _play_stream(incorrect_sound, incorrect_volume_db):
		return
	_play_sequence([200.0, 150.0], 0.15)


func play_combo(level: int) -> void:
	var base_freq := 700.0 + (level * 100.0)
	_play_sequence([base_freq, base_freq * 1.25, base_freq * 1.5], 0.06)


func play_game_over() -> void:
	_play_sequence([400.0, 350.0, 300.0, 200.0], 0.2)


func play_gunshot() -> void:
	_play_sequence([220.0, 110.0, 55.0], 0.06)


func play_tense_anger() -> void:
	if _play_stream(tense_anger_sound, tense_anger_volume_db):
		return
	_play_sequence([125.0, 105.0, 85.0, 65.0], 0.35)


## Estallido sónico / salida de hiperespacio (Star Wars shock boom)
func play_sonic_boom() -> void:
	var player := _get_available_player()
	if player == null:
		return

	var duration := 0.85
	var stream := AudioStreamGenerator.new()
	stream.mix_rate = 22050.0
	stream.buffer_length = duration + 0.05

	player.stream = stream
	player.volume_db = -1.5
	player.play()

	var playback: AudioStreamGeneratorPlayback = player.get_stream_playback()
	var sample_count := int(22050.0 * duration)
	var phase := 0.0

	for i in sample_count:
		var t := float(i) / float(sample_count)
		var freq := lerpf(360.0, 36.0, pow(t, 0.38))
		var increment := freq / 22050.0
		var noise := randf_range(-0.45, 0.45) if t < 0.09 else 0.0
		var tone := sin(phase * TAU) * 0.65
		var envelope := pow(1.0 - t, 1.8)
		var sample: float = (tone + noise) * envelope

		playback.push_frame(Vector2(sample, sample))
		phase += increment
		if phase >= 1.0:
			phase -= 1.0


## Vibración / zumbido cósmico premonitorio
func play_cosmic_rumble(duration: float = 2.2) -> void:
	var player := _get_available_player()
	if player == null:
		return

	var stream := AudioStreamGenerator.new()
	stream.mix_rate = 22050.0
	stream.buffer_length = duration + 0.05

	player.stream = stream
	player.volume_db = -3.5
	player.play()

	var playback: AudioStreamGeneratorPlayback = player.get_stream_playback()
	var sample_count := int(22050.0 * duration)
	var phase1 := 0.0
	var phase2 := 0.0

	for i in sample_count:
		var t := float(i) / float(sample_count)
		var inc1 := 48.0 / 22050.0
		var inc2 := 56.0 / 22050.0
		var envelope := lerpf(0.15, 0.75, pow(t, 1.4))
		var pulse := 0.7 + 0.3 * sin(t * 22.0 * TAU)
		var sample: float = (sin(phase1 * TAU) * 0.5 + sin(phase2 * TAU) * 0.4) * envelope * pulse

		playback.push_frame(Vector2(sample, sample))
		phase1 += inc1
		if phase1 >= 1.0:
			phase1 -= 1.0
		phase2 += inc2
		if phase2 >= 1.0:
			phase2 -= 1.0


## Tono misterioso / suspenso alienígena tras el destello sónico
func play_alien_suspense(duration: float = 1.8) -> void:
	var player := _get_available_player()
	if player == null:
		return

	var stream := AudioStreamGenerator.new()
	stream.mix_rate = 22050.0
	stream.buffer_length = duration + 0.05

	player.stream = stream
	player.volume_db = -5.0
	player.play()

	var playback: AudioStreamGeneratorPlayback = player.get_stream_playback()
	var sample_count := int(22050.0 * duration)
	var phase := 0.0

	for i in sample_count:
		var t := float(i) / float(sample_count)
		var vibrato := sin(t * 7.5 * TAU) * 18.0
		var freq := 460.0 + vibrato
		var increment := freq / 22050.0
		var envelope := sin(t * PI)
		var sample: float = sin(phase * TAU) * 0.45 * envelope

		playback.push_frame(Vector2(sample, sample))
		phase += increment
		if phase >= 1.0:
			phase -= 1.0


func play_npc_arrive() -> void:
	if _play_stream(npc_arrive_sound, npc_arrive_volume_db):
		return
	_play_sequence([880.0, 1100.0], 0.05)


func play_npc_timeout() -> void:
	_play_sequence([300.0, 250.0, 200.0], 0.12)


func play_drop() -> void:
	if _play_stream(drop_sound, drop_volume_db):
		return
	_play_tone(330.0, 0.06)


## Sonido procedural de pedo / defecación para el baño químico
func play_fart() -> void:
	var player := _get_available_player()
	if player == null:
		return

	var duration := 0.48
	var stream := AudioStreamGenerator.new()
	stream.mix_rate = 22050.0
	stream.buffer_length = duration + 0.05

	player.stream = stream
	player.volume_db = 1.0
	player.play()

	var playback: AudioStreamGeneratorPlayback = player.get_stream_playback()
	var sample_count := int(22050.0 * duration)
	var phase := 0.0

	for i in sample_count:
		var t := float(i) / float(sample_count)
		var flutter := sin(t * 28.0 * TAU) * 18.0
		var freq := maxf(40.0, 95.0 - (t * 48.0) + flutter)
		var increment := freq / 22050.0
		var noise := randf_range(-0.2, 0.2)
		var buzz := (phase * 2.0 - 1.0) * 0.45
		var env := sin(t * PI)
		var sample := (buzz + noise * 0.25) * env * 0.7

		playback.push_frame(Vector2(sample, sample))
		phase += increment
		if phase >= 1.0:
			phase -= 1.0


## Sonido de asfixia y colapso letal del NPC al comer caca
func play_npc_death() -> void:
	_play_sequence([240.0, 180.0, 110.0, 55.0], 0.14)


func _play_tone(frequency: float, duration: float) -> void:
	var player := _get_available_player()
	if player == null:
		return

	var stream := AudioStreamGenerator.new()
	stream.mix_rate = 22050.0
	stream.buffer_length = duration + 0.05

	player.stream = stream
	player.play()

	var playback: AudioStreamGeneratorPlayback = player.get_stream_playback()
	var sample_count := int(22050.0 * duration)
	var phase := 0.0
	var increment := frequency / 22050.0

	for i in sample_count:
		var t := float(i) / float(sample_count)
		var envelope := 1.0 - t  # Linear fade out
		var sample := sin(phase * TAU) * 0.3 * envelope
		playback.push_frame(Vector2(sample, sample))
		phase += increment
		if phase >= 1.0:
			phase -= 1.0


func _play_sequence(frequencies: Array, note_duration: float) -> void:
	for i in frequencies.size():
		var freq: float = frequencies[i]
		# Use a timer to stagger the notes
		get_tree().create_timer(i * note_duration).timeout.connect(
			_play_tone.bind(freq, note_duration)
		)


func _play_stream(stream: AudioStream, volume_db: float = -6.0, pitch_scale: float = 1.0) -> bool:
	if stream == null:
		return false
	var player := _get_available_player()
	if player == null:
		return false
	player.stream = stream
	player.volume_db = volume_db
	player.pitch_scale = pitch_scale
	player.play()
	return true


func _get_available_player() -> AudioStreamPlayer:
	for player in _players:
		if not player.playing:
			player.pitch_scale = 1.0
			return player
	# All busy, return the first one (will restart it)
	_players[0].pitch_scale = 1.0
	return _players[0]
