# frozen_string_literal: true

require "timeout"

module Soniox
  module Resources
    class STT < Base
      DEFAULT_MODEL = "stt-async-v5"
      PENDING_STATUSES = %w[queued processing].freeze

      def list(limit: 100, cursor: nil)
        validate_limit!(limit)
        request_get("/transcriptions", params: {limit: limit, cursor: cursor}, type: Types::TranscriptionsPage)
      end

      def count = request_get("/transcriptions/count", type: Types::Count)

      def each(limit: 100)
        return enum_for(__method__, limit: limit) unless block_given?

        cursor = nil
        seen_cursors = {}
        loop do
          page = list(limit: limit, cursor: cursor)
          page.transcriptions.each { |transcription| yield transcription }
          cursor = page.next_page_cursor
          break if cursor.to_s.empty?

          raise StateError, "Soniox pagination cursor repeated" if seen_cursors.key?(cursor)

          seen_cursors[cursor] = true
        end
      end
      alias list_all each

      def create(model: DEFAULT_MODEL, file_id: nil, audio_url: nil, client_reference_id: nil, config: nil)
        validate_audio_source!(file_id, audio_url)
        payload = config_hash(config).merge(
          model: model,
          file_id: file_id,
          audio_url: audio_url,
          client_reference_id: client_reference_id
        )
        request_post("/transcriptions", json: compact(payload), type: Types::Transcription)
      end

      def get(transcription_id)
        validate_id!(transcription_id, "transcription_id")
        request_get("/transcriptions/#{transcription_id}", type: Types::Transcription)
      end

      def get_or_nil(transcription_id)
        get(transcription_id)
      rescue NotFoundError
        nil
      end
      alias get_or_none get_or_nil

      def delete(transcription_id)
        validate_id!(transcription_id, "transcription_id")
        request_delete("/transcriptions/#{transcription_id}")
      end

      def delete_if_exists(transcription_id)
        delete(transcription_id)
      rescue NotFoundError
        nil
      end

      def delete_all(limit: 100)
        each(limit: limit) { |transcription| delete_if_exists(transcription.id) }
        nil
      end

      def destroy(transcription_id)
        transcription = get(transcription_id)
        delete(transcription_id)
        client.files.delete_if_exists(transcription.file_id) if transcription.file_id
        nil
      end

      def destroy_all(limit: 100)
        each(limit: limit) do |transcription|
          delete_if_exists(transcription.id)
          client.files.delete_if_exists(transcription.file_id) if transcription.file_id
        end
        nil
      end

      def get_transcript(transcription_id)
        validate_id!(transcription_id, "transcription_id")
        request_get("/transcriptions/#{transcription_id}/transcript", type: Types::Transcript)
      end

      def wait(transcription_id, interval: 5.0, timeout: nil, interval_sec: nil, timeout_sec: nil)
        interval = interval_sec unless interval_sec.nil?
        timeout = timeout_sec unless timeout_sec.nil?
        raise ValidationError, "interval must be non-negative" if interval.to_f.negative?

        deadline = monotonic + timeout if timeout
        loop do
          transcription = get(transcription_id)
          return transcription unless PENDING_STATUSES.include?(transcription.status)
          raise Timeout::Error, "Timed out waiting for transcription #{transcription_id}" if deadline && monotonic >= deadline

          client.configuration.sleeper.call(interval)
        end
      end

      def transcribe_from_url(audio_url:, **options)
        create(audio_url: audio_url, **options)
      end

      def transcribe_from_file_id(file_id:, **options)
        create(file_id: file_id, **options)
      end

      def transcribe_from_file(file:, filename: nil, client_reference_id: nil, **options)
        uploaded = client.files.upload(file, filename: filename, client_reference_id: client_reference_id)
        create(file_id: uploaded.id, client_reference_id: client_reference_id, **options)
      end

      def transcribe(audio_url: nil, file_id: nil, file: nil, filename: nil, client_reference_id: nil, **options)
        sources = [!audio_url.nil?, !file_id.nil?, !file.nil?].count(true)
        raise ValidationError, "Provide exactly one of audio_url, file_id, or file" unless sources == 1

        return transcribe_from_file(file: file, filename: filename, client_reference_id: client_reference_id, **options) if file
        return transcribe_from_file_id(file_id: file_id, client_reference_id: client_reference_id, **options) if file_id

        transcribe_from_url(audio_url: audio_url, client_reference_id: client_reference_id, **options)
      end

      def transcribe_file_with_webhook(file:, webhook_url:, webhook_auth: nil, config: nil, **options)
        webhook = client.webhooks.webhook_payload(webhook_url, auth: webhook_auth)
        transcribe_from_file(file: file, config: config_hash(config).merge(webhook), **options)
      end

      def transcribe_and_wait(delete_after: false, wait_interval: 5.0, wait_timeout: nil,
                              wait_interval_sec: nil, wait_timeout_sec: nil, **options)
        wait_interval = wait_interval_sec unless wait_interval_sec.nil?
        wait_timeout = wait_timeout_sec unless wait_timeout_sec.nil?
        transcription = transcribe(**options)
        transcription = wait(transcription.id, interval: wait_interval, timeout: wait_timeout)
        cleanup(transcription) if delete_after
        transcription
      end

      def transcribe_and_wait_with_tokens(delete_after: false, **options)
        transcription = transcribe_and_wait(delete_after: false, **options)
        transcript = get_transcript(transcription.id)
        cleanup(transcription) if delete_after
        transcript
      end

      def translate_from_url(audio_url:, **options)
        translation_options, transcription_options = split_translation_options(options)
        config = transcription_options.delete(:config)
        transcribe_from_url(audio_url: audio_url, **transcription_options,
                            config: translation_config(**translation_options, config: config))
      end

      def translate_from_file_id(file_id:, **options)
        translation_options, transcription_options = split_translation_options(options)
        config = transcription_options.delete(:config)
        transcribe_from_file_id(file_id: file_id, **transcription_options,
                                config: translation_config(**translation_options, config: config))
      end

      def translate_from_file(file:, **options)
        translation_options, transcription_options = split_translation_options(options)
        config = transcription_options.delete(:config)
        transcribe_from_file(file: file, **transcription_options,
                             config: translation_config(**translation_options, config: config))
      end

      def translate(**options)
        translation_options, transcription_options = split_translation_options(options)
        config = transcription_options.delete(:config)
        transcribe(**transcription_options,
          config: translation_config(**translation_options, config: config))
      end

      def translate_and_wait(**options)
        translation_options, transcription_options = split_translation_options(options)
        config = transcription_options.delete(:config)
        transcribe_and_wait(**transcription_options,
          config: translation_config(**translation_options, config: config))
      end

      def translate_and_wait_with_tokens(**options)
        translation_options, transcription_options = split_translation_options(options)
        config = transcription_options.delete(:config)
        transcribe_and_wait_with_tokens(**transcription_options,
          config: translation_config(**translation_options, config: config))
      end

      private

      def validate_audio_source!(file_id, audio_url)
        count = [!file_id.nil?, !audio_url.nil?].count(true)
        raise ValidationError, "Provide exactly one of file_id or audio_url" unless count == 1
      end

      def monotonic
        Process.clock_gettime(Process::CLOCK_MONOTONIC)
      end

      def cleanup(transcription)
        delete(transcription.id)
        client.files.delete_if_exists(transcription.file_id) if transcription.file_id
      end

      def split_translation_options(options)
        options = options.dup
        translation = {
          to: options.delete(:to),
          source: options.delete(:source),
          between: options.delete(:between)
        }
        [translation, options]
      end

      def translation_config(to:, source:, between:, config: nil)
        raise ValidationError, "Provide exactly one of to or between" if to.nil? == between.nil?
        raise ValidationError, "source is only valid with to" if source && to.nil?

        result = config_hash(config).dup
        result[:enable_language_identification] = true
        if to
          validate_language!(to)
          result[:translation] = {type: "one_way", target_language: to}
          if source
            validate_language!(source)
            result[:language_hints] = [source]
            result[:language_hints_strict] = true
          end
        else
          raise ValidationError, "between must contain two language codes" unless between.respond_to?(:to_a) && between.to_a.size == 2

          a, b = between.to_a
          validate_language!(a)
          validate_language!(b)
          result[:translation] = {type: "two_way", language_a: a, language_b: b}
        end
        result
      end

      def validate_language!(language)
        raise ValidationError, "language codes must be ISO 639-1" unless language.to_s.match?(/\A[a-z]{2}\z/i)
      end
    end
  end
end
