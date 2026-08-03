USE [ventas]
GO
SET ANSI_NULLS ON
GO
SET QUOTED_IDENTIFIER ON
GO
/*	Autor		: Arvi
    Fecha		: 2026-07-23
    Descripcion	: Proyecto MES. Objeto generico del Sistema de Costos que ejecuta APIs. Se utiliza este server 'puente' 
                    ya que el de costos no soporta llamado API via OaMethd debido a la version 2012 de SQL Server que 
                    tiene instalado.
	Modificacion: 
*/
CREATE PROC CTSSch.CallAPI
    @psURL NVARCHAR(4000)           = ''
    , @psPostData NVARCHAR(MAX)     = ''
    , @psIdRequest NVARCHAR(MAX)    = ''
    , @pnClaUsuarioMod INT
    , @psBearerToken VARCHAR(8000)  = NULL
    , @psApigeeApiKey VARCHAR(8000) = NULL
    , @psMethod VARCHAR(10)         = 'POST'
    , @psContentType VARCHAR(60)    = 'application/json'
    , @pnEsDebug INT = 0
AS  
BEGIN  
    SET NOCOUNT ON;
    SET TEXTSIZE 2147483647;  

    DECLARE @nObject INT
        , @nResult INT
        , @sResponseValue NVARCHAR(MAX)
        , @nRetry INT = 1
        , @nMaxRetries INT = 3    -- * Intentará hasta 3 veces en caso de Deadlock
        , @sBodyToSend NVARCHAR(MAX)
		, @sDeadlockError NVARCHAR(MAX) = 'La solicitud no pudo ser procesada en este momento. Por favor, realice el intento otra vez.';
    
    SET @sBodyToSend = CASE WHEN UPPER(@psMethod) = 'GET' THEN NULL ELSE @psPostData END;

    WHILE @nRetry <= @nMaxRetries
    BEGIN
        BEGIN TRY  
            -- * Reiniciar el objeto en cada intento por si quedó basura de un error anterior
            SET @nObject = NULL;

            -- * 1. Registrar inicio en bitácora
            IF NOT EXISTS (SELECT 1 FROM CTSSch.CtsAPICallLog WITH (NOLOCK) WHERE Id = @psIdRequest)
            BEGIN
                INSERT INTO CTSSch.CtsAPICallLog (Id, [URL], Method, RequestBody, CreatedAt, RequestBy)  
                SELECT @psIdRequest, @psURL, UPPER(@psMethod), @psPostData, GETDATE(), @pnClaUsuarioMod;
            END

            -- * 2. Crear instancia OLE
            EXEC @nResult = sp_OACreate 'WinHttp.WinHttpRequest.5.1', @nObject OUT;  
            IF @nResult <> 0 RAISERROR('Error al crear objeto WinHttp.', 16, 1);
                           
            -- * 3. Configurar conexión
            EXEC @nResult = sp_OAMethod @nObject, 'Open', NULL, @psMethod, @psURL, 'false';
            
            -- * Solo mandamos Content-Type si no es GET (o si lleva cuerpo)
            IF @sBodyToSend IS NOT NULL
                EXEC @nResult = sp_OAMethod @nObject, 'SetRequestHeader', NULL, 'Content-Type', @psContentType;  
              
            -- * Header: Bearer Token
            IF @psBearerToken IS NOT NULL AND @psBearerToken <> ''  
            BEGIN  
                DECLARE @sAuthHeader VARCHAR(8000) = 'Bearer ' + @psBearerToken;  
                EXEC @nResult = sp_OAMethod @nObject, 'SetRequestHeader', NULL, 'Authorization', @sAuthHeader;  
            END  
              
            -- * Header: API Key (Apigee)
            IF @psApigeeApiKey IS NOT NULL AND @psApigeeApiKey <> ''  
            BEGIN  
                EXEC @nResult = sp_OAMethod @nObject, 'SetRequestHeader', NULL, 'APIKey', @psApigeeApiKey;  
            END  
              
            -- * Configurar tiempo de timeout
            EXEC @nResult = sp_OAMethod @nObject, 'SetTimeouts', NULL, 600000, 600000, 600000, 600000;
              
            -- 4. Enviar Request
            EXEC @nResult = sp_OAMethod @nObject, 'Send', NULL, @sBodyToSend;  
            IF @nResult <> 0 RAISERROR('Error al enviar petición al API.', 16, 1);
              
            -- * 5. Leer Respuesta
            IF OBJECT_ID('tempdb..#ResponseLocal') IS NOT NULL DROP TABLE #ResponseLocal;
            CREATE TABLE #ResponseLocal(Json_Table nvarchar(max));
            
            INSERT INTO #ResponseLocal(Json_Table)  
            EXEC sp_OAGetProperty @nObject, 'responseText';

            SELECT @sResponseValue = Json_Table FROM #ResponseLocal;
            DROP TABLE #ResponseLocal;
              
            -- * 6. Actualizar Bitácora con Respuesta Exitosa
            UPDATE t  
            SET ResponseBody            = @sResponseValue  
                , UpdatedAt             = GETDATE()
                , DurationMilliseconds  = DATEDIFF(MILLISECOND, CreatedAt, GETDATE())  
            FROM CTSSch.CtsAPICallLog t  
            WHERE Id = @psIdRequest;  
              
            -- * Limpieza
            EXEC sp_OADestroy @nObject;  
            
            -- * ÉXITO: Forzamos la salida del bucle
            SET @nRetry = @nMaxRetries + 1;

        END TRY  
        BEGIN CATCH  
            -- * Manejo de objetos OLE
            IF @nObject IS NOT NULL EXEC sp_OADestroy @nObject;  
            IF OBJECT_ID('tempdb..#ResponseLocal') IS NOT NULL DROP TABLE #ResponseLocal;

            -- * Reintento por Deadlock cuando tenemos intentos disponibles
            IF ERROR_NUMBER() = 1205 AND @nRetry < @nMaxRetries
            BEGIN
                SET @nRetry = @nRetry + 1;
                WAITFOR DELAY '00:00:00.100';   -- * Espera 100ms antes de reintentar
                CONTINUE;
            END
            
            -- * Si llegamos aquí, es un error real o se agotaron los reintentos
            DECLARE @FinalErrorMsg NVARCHAR(MAX);
            IF ERROR_NUMBER() = 1205
                SET @FinalErrorMsg = @sDeadlockError;
            ELSE
                SET @FinalErrorMsg = ERROR_MESSAGE();

            -- * Actualizar Bitácora con Error y Duración
            UPDATE CTSSch.CtsAPICallLog  
            SET ResponseBody            = 'ERROR: ' + @FinalErrorMsg 
                , UpdatedAt             = GETDATE()
                , DurationMilliseconds  = DATEDIFF(MILLISECOND, CreatedAt, GETDATE())
            WHERE Id = @psIdRequest;

            -- * Lanzar el error al proceso padre
            ;THROW;  
        END CATCH  
    END -- * Fin WHILE
END

GO
